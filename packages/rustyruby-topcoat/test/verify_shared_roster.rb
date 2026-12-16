# Run from a generated roster directory with the installed gem on PATH.
require "tmpdir"
require "socket"
require "net/http"
require "open3"
require_relative "../script/roster_contract"
require_relative "../../rustyruby-seaorm/lib/rustyruby/seaorm/runtime"

def sql(path, statement)
  output, error, status = Open3.capture3("sqlite3", path, statement)
  raise error unless status.success?
  output
end

def with_server(path, log)
  port = TCPServer.open("127.0.0.1", 0) { |s| s.addr[1] }
  url = URI("http://127.0.0.1:#{port}/")
  pid = Process.spawn({"HOST" => "127.0.0.1", "PORT" => port.to_s},
    "rustyrb-topcoat", "run", "app.rb", "--database", path, out: log, err: [:child, :out])
  begin
    1200.times do
      raise File.read(log) if Process.waitpid(pid, Process::WNOHANG)
      response = begin
        Net::HTTP.get_response(url)
      rescue Errno::ECONNREFUSED
        sleep 0.25
        next
      end
      raise File.read(log) unless response.is_a?(Net::HTTPSuccess)
      return yield(url.to_s, response.body)
    end
    raise "Roster server timeout"
  ensure
    begin
      Process.kill("TERM", pid)
      Process.waitpid(pid)
    rescue Errno::ECHILD, Errno::ESRCH
    end
  end
end

abort "Run inside a generated roster starter" unless File.read("app.rb").start_with?(RosterContract.model)
Dir.mktmpdir("topcoat-native-") do |tmp|
  path = File.join(tmp, "native crew.sqlite")
  log = File.join(tmp, "server.log")
  sql(path, RustyRuby::SeaORM::Runtime.new(RosterContract::SCHEMA).ddl.join(";"))
  schema = sql(path, ".schema")
  with_server(path, log) do |_, html|
    raise "Unexpected seed" if html.include?('class="record-row crew_member-row"')
  end
  raise "Unexpected records" unless sql(path, "SELECT count(*) FROM crew_members") == "0\n"
  RosterContract::SAMPLE.each do |row|
    values = row.fields.map { |v| "'#{v.gsub("'", "''")}'" }
    sql(path, "INSERT INTO crew_members(name,role,hours) VALUES (#{values.join(',')})")
  end
  browser = File.expand_path("../examples/roster_browser.cjs", __dir__)
  with_server(path, log) do |url, _|
    system("node", browser, url, exception: true)
    raise "Save missing" unless sql(path, "SELECT name,role,hours FROM crew_members WHERE id=2") == "Hopper|Admiral|21\n"
  end
  with_server(path, log) do |url, _|
    system("node", browser, url, "--reopened", exception: true)
    sql(path, "UPDATE crew_members SET id=4294967297 WHERE id=1")
    system("node", File.join(__dir__, "shared_roster_browser.cjs"), url, exception: true)
  end
  raise "Schema changed" unless sql(path, ".schema") == schema
  raise "Integrity failure" unless sql(path, "pragma integrity_check") == "ok\n"
  puts "Native empty open, save, restart and unchanged schema passed"
end
