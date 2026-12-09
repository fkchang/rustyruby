require "digest"
require "fileutils"
require_relative "loco"

module Ruby2Rust
  class LocoDev
    ROOT = File.expand_path("../..", __dir__)
    POLL = 0.1

    def initialize(path)
      @app = File.realpath(path || File.join(ROOT, "experiments/loco"))
      raise ArgumentError, "expected a Ruby app directory: #{@app}" unless File.directory?(@app)
      @host = ENV.fetch("RUBY2RUST_LOCO_HOST", File.join(ROOT, "target/loco/posts_reference"))
      id = Digest::SHA256.hexdigest(@app)[0, 12]
      @work = File.expand_path(ENV.fetch("RUBY2RUST_DEV_DIR", File.join(ROOT, "target/loco/dev", id)))
      @crate = File.join(@work, "crate")
      @target = File.join(@work, "build")
      @env = {"CARGO_TARGET_DIR" => @target, "DATABASE_URL" => ENV.fetch("DATABASE_URL", "sqlite://#{@work}/development.sqlite?mode=rwc")}
      if !ENV.key?("RUSTUP_TOOLCHAIN") && system("rustup", "run", "1.94.0", "rustc", "--version", out: File::NULL, err: File::NULL)
        @env["RUSTUP_TOOLCHAIN"] = "1.94.0"
      end
    end

    def run
      $stdout.sync = true
      raise ArgumentError, "run ./experiments/loco/prepare first (missing posts scaffold)" unless File.file?(File.join(@host, "src/controllers/posts.rs"))
      FileUtils.mkdir_p(@work)
      File.open(File.join(@work, "watch.lock"), "a") do |lock|
        raise ArgumentError, "another bin/dev owns #{@work}" unless lock.flock(File::LOCK_EX | File::LOCK_NB)
        %w[INT TERM].each { |signal| Signal.trap(signal) { @stopping = true } }
        begin
          prepare_crate
          puts "[dev] watching #{@app}"
          previous = nil
          until @stopping
            reap_server
            state = snapshot
            if state != previous
              previous = state
              previous = nil if refresh(state) == :stale
            end
            sleep POLL
          end
        ensure
          stop(@builder)
          stop(@server)
        end
      end
    end

    private

    def prepare_crate
      FileUtils.mkdir_p(@crate)
      inputs = Dir.glob("{Cargo.toml,Cargo.lock,src/**/*,config/**/*,migration/**/*}", base: @host)
      inputs.each do |name|
        next if name == "src/controllers/posts.rs"
        source = File.join(@host, name)
        next unless File.file?(source)
        dest = File.join(@crate, name)
        next if File.file?(dest) && FileUtils.compare_file(source, dest)
        FileUtils.mkdir_p(File.dirname(dest))
        FileUtils.cp(source, dest)
      end
    end

    def snapshot
      Loco.project_files(@app).to_h do |file|
        [file, File.binread(file)]
      end
    rescue Errno::ENOENT # Editor renamed a file while it was being read.
      retry
    end

    def refresh(state)
      source = Loco.project_controller(@app)
      return if source == @active_source && @server
      file = File.join(@crate, "src/controllers/posts.rs")
      File.write(file, source) unless File.file?(file) && File.binread(file) == source
      puts "[dev] building"
      @builder = spawn_child("cargo", "build", "--quiet", "--bin", "posts_reference-cli")
      until (finished = Process.waitpid2(@builder, Process::WNOHANG))
        return if @stopping
        sleep POLL
      end
      @builder = nil
      unless finished.last.success?
        warn "[dev] build failed"
        return
      end
      return if @stopping
      return :stale if snapshot != state
      stop(@server)
      @server = nil
      @server = spawn_child(File.join(@target, "debug/posts_reference-cli"), "start")
      @active_source = source
      puts "[dev] started pid #{@server}"
    rescue Ruby2Rust::Unsupported, Errno::ENOENT => error
      warn "[dev] #{error.message}"
    end

    def spawn_child(*argv)
      Process.spawn(@env, *argv, chdir: @crate, pgroup: true)
    end

    def reap_server
      return unless @server
      return unless (result = Process.waitpid2(@server, Process::WNOHANG))
      warn "[dev] server exited (#{result.last})"
      @server = nil
    end

    def stop(pid)
      return unless pid
      Process.kill("TERM", -pid)
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 3
      until Process.waitpid(pid, Process::WNOHANG)
        if Process.clock_gettime(Process::CLOCK_MONOTONIC) >= deadline
          Process.kill("KILL", -pid)
          Process.waitpid(pid)
          break
        end
        sleep 0.02
      end
    rescue Errno::ESRCH, Errno::ECHILD
      nil
    end
  end
end
