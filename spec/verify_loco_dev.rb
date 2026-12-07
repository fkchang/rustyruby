require "fileutils"
require "json"
require "net/http"
require "rbconfig"
require "socket"
require "tmpdir"
require "timeout"

# A real HTTP smoke test for the Loco development loop. It intentionally uses
# an isolated source file, database, and build directory so edits and rows in
# the developer's app are never touched.
module LocoDevChecks
  ROOT = File.expand_path("..", __dir__)
  VALIDATED = "class Post < ApplicationRecord\n  validates :title, presence: true\nend\n"
  PLAIN = "class Post < ApplicationRecord\nend\n"
  DEADLINE = Integer(ENV.fetch("RUBY2RUST_DEV_TEST_TIMEOUT", "300"))

  def self.port
    server = TCPServer.new("127.0.0.1", 0)
    server.addr[1]
  ensure
    server&.close
  end

  def self.request(port, method, path, data = nil)
    uri = URI("http://127.0.0.1:#{port}#{path}")
    http = Net::HTTP.new(uri.host, uri.port, nil)
    http.open_timeout = 0.5
    http.read_timeout = 2
    req = method == :post ? Net::HTTP::Post.new(uri) : Net::HTTP::Get.new(uri)
    if data
      req["Content-Type"] = "application/json"
      req.body = JSON.generate(data)
    end
    response = http.request(req)
    content_type = response["content-type"].to_s
    body = content_type.start_with?("application/json") ? JSON.parse(response.body) : response.body
    [response.code.to_i, body, content_type]
  rescue Errno::ECONNREFUSED, Errno::ECONNRESET, EOFError, Net::OpenTimeout, Net::ReadTimeout
    nil
  end

  class FifoClient
    def initialize(dir)
      @ready = File.join(dir, "ready")
      @request_path = File.join(dir, "requests.fifo")
      @response_path = File.join(dir, "responses.fifo")
      File.mkfifo(@request_path, 0o600)
      File.mkfifo(@response_path, 0o600)
      @requests = File.open(@request_path, File::RDWR | File::NONBLOCK)
      @responses = File.open(@response_path, File::RDWR | File::NONBLOCK)
      @buffer = +""
    end

    attr_reader :ready, :request_path, :response_path

    def available?
      return false unless File.file?(@ready)
      Process.kill(0, Integer(File.read(@ready).strip)) == 1
    rescue ArgumentError, Errno::ESRCH
      false
    end

    def call(method, path, body = nil)
      return nil unless available?
      payload = {method: method.to_s.upcase, path: path}
      payload[:body] = body if body
      @requests.write(JSON.generate(payload) + "\n")
      @requests.flush
      until (newline = @buffer.index("\n"))
        return nil unless IO.select([@responses], nil, nil, 2)
        @buffer << @responses.read_nonblock(65_536)
      end
      line = @buffer.slice!(0..newline)
      reply = JSON.parse(line)
      [Integer(reply.fetch("status")), reply["body"], reply.fetch("content_type")]
    rescue IO::WaitReadable, Errno::EPIPE, EOFError
      nil
    end

    def close
      @requests.close
      @responses.close
    end
  end

  def self.copy_scaffold(from, to)
    FileUtils.mkdir_p(to)
    Dir.children(from).each do |name|
      next if %w[target .git .loco].include?(name) || name.match?(/\.(db|sqlite|sqlite3)(-shm|-wal)?\z/)
      path = File.join(from, name)
      raise "scaffold contains symlink: #{path}" if File.symlink?(path)
      FileUtils.cp_r(path, to)
    end
    FileUtils.mkdir_p(File.join(to, "src/bin"))
    FileUtils.cp(File.join(ROOT, "spec/fixtures/loco_dev_requests.rs"), File.join(to, "src/bin/main.rs"))
    manifest = File.join(to, "Cargo.toml")
    unless File.read(manifest).match?(/^\[dependencies\.tower\]/)
      File.open(manifest, "a") { |file| file.puts "\n[dependencies.tower]\nversion = \"0.5\"\nfeatures = [\"util\"]" }
    end
  end

  def self.wait_for(label, pid, log, timeout: DEADLINE)
    start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    loop do
      result = yield
      return [result, Process.clock_gettime(Process::CLOCK_MONOTONIC) - start] if result
      unless Process.kill(0, pid) == 1
        raise "dev process exited while waiting for #{label}:\n#{File.read(log).lines.last(80).join}"
      end
      if Process.clock_gettime(Process::CLOCK_MONOTONIC) - start > timeout
        raise "timed out waiting for #{label}:\n#{File.read(log).lines.last(80).join}"
      end
      sleep 0.15
    end
  rescue Errno::ESRCH
    raise "dev process exited while waiting for #{label}:\n#{File.read(log).lines.last(80).join}"
  end

  def self.expect!(result, status, label)
    raise "#{label}: expected HTTP #{status}, got #{result.inspect}" unless result&.first == status
    result[1]
  end

  def self.stop(pid)
    Process.kill("TERM", pid)
    Timeout.timeout(8) { Process.wait(pid) }
  rescue Errno::ESRCH, Errno::ECHILD
    nil
  rescue Timeout::Error
    Process.kill("KILL", pid) rescue nil
    Process.wait(pid) rescue nil
  end

  def self.verify(scaffold, in_process: false)
    raise "missing generated SQLite Loco scaffold: #{scaffold}" unless File.file?(File.join(scaffold, "Cargo.toml"))
    raise "missing bin/dev" unless File.file?(File.join(ROOT, "bin/dev"))
    chosen_port = port unless in_process
    Dir.mktmpdir("ruby2rust-loco-dev-") do |dir|
      app = File.join(dir, "ruby_app")
      FileUtils.mkdir_p(app)
      FileUtils.cp_r(%w[config app].map { |name| File.join(ROOT, "examples/loco", name) }, app)
      routes = File.join(app, "config/routes.rb")
      original_routes = File.read(routes)
      source = File.join(app, "app/models/post.rb")
      log = File.join(dir, "dev.log")
      File.write(source, VALIDATED)
      client = FifoClient.new(dir) if in_process
      host = File.join(dir, "host")
      copy_scaffold(scaffold, host) if in_process
      if (seed = ENV["RUBY2RUST_DEV_TEST_SEED"])
        build = File.join(dir, "build", "build")
        FileUtils.mkdir_p(File.dirname(build))
        FileUtils.cp_r(seed, build) unless system("cp", "-cR", seed, build, out: File::NULL, err: File::NULL)
      end
      env = {
        "PORT" => chosen_port&.to_s,
        "BINDING" => "127.0.0.1",
        "DATABASE_URL" => "sqlite://#{dir}/posts.sqlite?mode=rwc",
        "RUBY2RUST_DEV_DIR" => File.join(dir, "build"),
        "RUBY2RUST_LOCO_HOST" => in_process ? host : scaffold,
        "CARGO_TARGET_DIR" => ENV.fetch("CARGO_TARGET_DIR", File.join(ROOT, "target/loco/build")),
        "MAILER_SMTP_ENABLE" => "false"
      }
      if client
        env["R2R_REQUEST_FIFO"] = client.request_path
        env["R2R_RESPONSE_FIFO"] = client.response_path
        env["R2R_READY_FILE"] = client.ready
      end
      send_request = ->(method, path, body = nil) { client ? client.call(method, path, body) : request(chosen_port, method, path, body) }
      output = File.open(log, "w")
      pid = Process.spawn(env, RbConfig.ruby, File.join(ROOT, "bin/dev"), app,
        chdir: ROOT, out: output, err: output, pgroup: true)
      output.close
      begin
        _, boot = wait_for("server startup", pid, log) { send_request.call(:get, "/api/posts/999999999") }
        title = "Ada & Bo <script>"
        created = expect!(send_request.call(:post, "/api/posts", {title: title}), 201, "create")
        id = created.fetch("id")
        show = "/api/posts/#{id}"
        page = "/posts/#{id}"
        api = send_request.call(:get, show)
        raise "JSON show changed" unless expect!(api, 200, "persisted show")["title"] == title && api[2].start_with?("application/json")
        html = send_request.call(:get, page)
        body = expect!(html, 200, "browser show")
        raise "expected HTML with escaped title: #{html.inspect}" unless html[2].start_with?("text/html") &&
          body.include?("Ada &amp; Bo &lt;script&gt;") && !body.include?(title)
        missing = send_request.call(:get, "/posts/999999999")
        expect!(missing, 404, "missing HTML post")
        raise "missing browser post should render HTML" unless missing[2].start_with?("text/html")

        view_path = File.join(app, "app/views/posts/show.rb")
        text = File.read(view_path)
        edited = text.sub(/(["'])Post\1/, '"Post details"')
        raise "view fixture heading missing" if edited == text
        offset = File.size(log)
        File.write(view_path, text.sub("@post.title", "@post.unknown"))
        wait_for("view diagnostic", pid, log) do
          File.read(log).byteslice(offset..-1).to_s.include?("app/views/posts/show.rb:")
        end
        raise "bad view edit replaced working page" unless expect!(send_request.call(:get, page), 200, "last good page") == body
        File.write(view_path, edited)
        _, view_time = wait_for("view edit", pid, log) do
          result = send_request.call(:get, page)
          result if result && result[0] == 200 && result[1].include?("<h1>Post details</h1>")
        end
        puts format("Edited Phlex heading served in %.3fs.", view_time)
        expect!(send_request.call(:post, "/api/posts", {title: ""}), 422, "validation")

        # Wait for the compiler diagnostic, then prove the serving generation
        # stayed valid and the original database row remains accessible.
        offset = File.size(log)
        File.write(source, VALIDATED + "unknown_validation :title\n")
        wait_for("invalid edit diagnostic", pid, log) do
          text = File.read(log).byteslice(offset..-1).to_s
          text if text.include?("post.rb:4:") && text.include?("expected class Post")
        end
        expect!(send_request.call(:post, "/api/posts", {title: ""}), 422, "failed edit retained validation")
        raise "existing row changed after invalid edit" unless expect!(send_request.call(:get, show), 200, "show after failed edit")["title"] == title

        File.write(source, PLAIN)
        accepted, removal = wait_for("validation removal", pid, log) do
          result = send_request.call(:post, "/api/posts", {title: ""})
          result if result&.first == 201
        end
        expect!(accepted, 201, "blank title after removal")
        raise "existing row lost after reload" unless expect!(send_request.call(:get, show), 200, "show after removal")["title"] == title

        File.write(source, VALIDATED)
        rejected, recovery = wait_for("validation recovery", pid, log) do
          result = send_request.call(:post, "/api/posts", {title: ""})
          result if result&.first == 422
        end
        expect!(rejected, 422, "blank title after recovery")
        raise "existing row lost after recovery" unless expect!(send_request.call(:get, show), 200, "show after recovery")["title"] == title

        File.write(routes, original_routes.sub("[:create, :show]", "[:show]"))
        _, route_removal = wait_for("create route removal", pid, log) do
          result = send_request.call(:post, "/api/posts", {title: "Route check"})
          result if result && [404, 405].include?(result.first)
        end
        raise "existing row lost after route edit" unless expect!(send_request.call(:get, show), 200, "show after route edit")["title"] == title
        File.write(routes, original_routes)
        _, route_recovery = wait_for("create route recovery", pid, log) do
          result = send_request.call(:post, "/api/posts", {title: ""})
          result if result&.first == 422
        end
        raise "existing row lost after route recovery" unless expect!(send_request.call(:get, show), 200, "show after route recovery")["title"] == title
        puts "Loco dev loop passed: create 201, validation 422, failed edit retained old app, removal 201, recovery 422, create route removed and restored, existing row survived."
        puts format("Save-to-first-correct-response: validation removal %.3fs, recovery %.3fs; route removal %.3fs, recovery %.3fs (startup %.3fs).", removal, recovery, route_removal, route_recovery, boot)
      ensure
        stop(pid)
        client&.close
      end
    end
  end
end

if $PROGRAM_NAME == __FILE__
  in_process = ARGV.delete("--in-process")
  scaffold = File.expand_path(ARGV.fetch(0, File.join(LocoDevChecks::ROOT, "target/loco/posts_reference")))
  begin
    LocoDevChecks.verify(scaffold, in_process: !!in_process)
  rescue Errno::EPERM, Errno::EACCES => e
    raise if in_process
    warn "SKIP: local TCP sockets are restricted (#{e.class}: #{e.message}). Run `ruby spec/verify_loco_dev.rb --in-process #{scaffold}` here, or omit --in-process on a host permitting loopback binding."
  end
end
