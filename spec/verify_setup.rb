require "fileutils"
require "json"
require "open3"
require "rbconfig"
require "stringio"
require "tmpdir"
require_relative "../lib/rustyruby/commands"

module SetupChecks
  RUBY = RbConfig.ruby
  CLI = File.expand_path("../bin/rustyrb", __dir__)

  def self.script(path, body)
    File.write(path, "#!#{RUBY}\n" + body)
    File.chmod(0755, path)
  end

  def self.expect_error(text)
    begin
      yield
    rescue RustyRuby::Toolchain::Error => error
      raise "wrong error: #{error.message}" unless error.message.include?(text)
      return
    end
    raise "expected error containing #{text.inspect}"
  end

  def self.with_environment(values)
    previous = values.to_h { |key, _| [key, ENV[key]] }
    values.each { |key, value| value ? ENV[key] = value : ENV.delete(key) }
    yield
  ensure
    previous.each { |key, value| value ? ENV[key] = value : ENV.delete(key) }
  end

  def self.verify
    Dir.mktmpdir("rustyruby-setup-check-") do |dir|
      bin = File.join(dir, "bin")
      templates = File.join(dir, "templates")
      FileUtils.mkdir_p([bin, templates])
      rustc = File.join(templates, "rustc")
      cargo = File.join(templates, "cargo")
      rustup = File.join(templates, "rustup")
      log = File.join(dir, "install.log")
      script(rustc, <<~'RUBY')
        abort "auto-install must be disabled" unless ENV["RUSTUP_AUTO_INSTALL"] == "0"
        if ARGV == ["--version"]
          puts "rustc #{ENV.fetch('FAKE_RUST_VERSION', '1.98.1')} (fixture)"
          exit
        end
        abort "simulated linker failure" if ENV["FAKE_LINK_FAIL"] == "1"
        output = ARGV.fetch(ARGV.index("-o") + 1)
        source = File.read(ARGV.find { |arg| arg.end_with?(".rs") })
        message = if ARGV.include?("--test")
          "test result: ok. 1 passed; 0 failed"
        elsif source.include?("rustyruby-ready")
          "rustyruby-ready"
        else
          "application-ran"
        end
        File.write(output, "#!#{RbConfig.ruby}\nputs #{message.inspect}\n")
        File.chmod(0755, output)
      RUBY
      script(cargo, 'abort "unexpected Cargo operation" unless ARGV == ["--version"]; puts "cargo 1.98.1 (fixture)"')
      script(rustup, <<~'RUBY')
        require "fileutils"
        File.open(ENV.fetch("FAKE_LOG"), "a") { |file| file.puts(ARGV.join(" ")) }
        abort "unexpected rustup operation" unless ARGV == ["toolchain", "install", "1.98.1", "--profile", "minimal", "--no-self-update"]
        abort "simulated download failure" if ENV["FAKE_INSTALL_FAIL"] == "1"
        bin = File.join(ENV.fetch("CARGO_HOME"), "bin")
        FileUtils.mkdir_p(bin)
        FileUtils.cp(ENV.fetch("FAKE_RUSTC"), File.join(bin, "rustc"))
        FileUtils.cp(ENV.fetch("FAKE_CARGO"), File.join(bin, "cargo"))
      RUBY
      script(File.join(bin, "curl"), <<~'RUBY')
        File.open(ENV.fetch("FAKE_LOG"), "a") { |file| file.puts("download #{ARGV.last}") }
        abort "wrong installer URL" unless ARGV.last == "https://sh.rustup.rs"
        File.write(ARGV.fetch(ARGV.index("--output") + 1), <<~SH)
          printf '%s\n' "$*" >> "$FAKE_LOG"
          /bin/mkdir -p "$CARGO_HOME/bin"
          /bin/cp "$FAKE_RUSTUP" "$CARGO_HOME/bin/rustup"
        SH
      RUBY
      environment = {"PATH" => bin, "CARGO_HOME" => File.join(dir, "cargo"),
                     "RUSTUP_HOME" => File.join(dir, "rustup"), "XDG_CONFIG_HOME" => File.join(dir, "config"),
                     "RUSTUP_TOOLCHAIN" => nil, "FAKE_LOG" => log, "FAKE_RUSTC" => rustc,
                     "FAKE_CARGO" => cargo, "FAKE_RUSTUP" => rustup}
      Dir.chdir(dir) do
        with_environment(environment) do
          toolchain = RustyRuby::Toolchain.new
          output = StringIO.new
          setup = RustyRuby::Setup.new(toolchain, input: StringIO.new, output: output)
          raise "missing doctor passed" if setup.doctor
          raise "doctor installed tools" if File.exist?(log) || File.exist?(toolchain.preference_file)
          expect_error("setup --yes") { setup.run(repl: false) }
          input = StringIO.new("n\n")
          input.define_singleton_method(:tty?) { true }
          expect_error("declined") { RustyRuby::Setup.new(toolchain, input: input, output: output).run(repl: false) }
          raise "decline installed tools" if File.exist?(log)

          approval = StringIO.new("\n")
          approval.define_singleton_method(:tty?) { true }
          RustyRuby::Setup.new(toolchain, input: approval, output: output).run(repl: false)
          events = File.read(log)
          raise "installer flags wrong" unless events.include?("--no-modify-path --default-toolchain none")
          raise "changed global default" if events.lines.any? { |line| line.start_with?("default ") }
          raise "no per-command selection" unless toolchain.environment["RUSTUP_TOOLCHAIN"] == "1.98.1"
          setup.run(repl: false)
          raise "repeat setup reinstalled tools" unless File.read(log) == events
          legacy_preference = File.join(dir, "config/ruby2rust/toolchain.json")
          FileUtils.mkdir_p(File.dirname(legacy_preference))
          FileUtils.mv(toolchain.preference_file, legacy_preference)
          legacy_contents = File.read(legacy_preference)
          toolchain.refresh
          raise "legacy preference ignored" unless toolchain.environment["RUSTUP_TOOLCHAIN"] == "1.98.1"
          raise "reading legacy preference wrote new state" if File.exist?(toolchain.preference_file)
          toolchain.remember("1.98.2")
          toolchain.refresh
          raise "new preference did not take precedence" unless toolchain.environment["RUSTUP_TOOLCHAIN"] == "1.98.2"
          raise "legacy preference changed" unless File.read(legacy_preference) == legacy_contents
          toolchain.remember("1.98.1")
          raise "ready doctor failed" unless setup.doctor
          raise "doctor changed installation" unless File.read(log) == events
          with_environment("FAKE_LINK_FAIL" => "1") { expect_error("compile/link") { setup.doctor } }
          with_environment("FAKE_RUST_VERSION" => "1.80.0") do
            raise "old compiler accepted" if setup.doctor
          end

          app = File.join(dir, "main.rb")
          File.write(app, "puts \"application-ran\"\n")
          out, err, status = Open3.capture3(RUBY, CLI, "run", app)
          raise "installed tools not found without shell restart: #{out}#{err}" unless status.success? && out == "application-ran\n"

          # Fresh missing-tool environment: CI cannot silently trigger downloads.
          with_environment("CARGO_HOME" => File.join(dir, "missing"), "XDG_CONFIG_HOME" => File.join(dir, "other-config")) do
            out, err, status = Open3.capture3(RUBY, CLI, "run", app)
            raise "missing first-run guidance: #{out}#{err}" unless !status.success? && err.include?("setup --yes")
            with_environment("RUSTUP_TOOLCHAIN" => "user-choice") do
              expect_error("explicitly selected") { RustyRuby::Setup.new(output: output).run(yes: true, repl: false) }
            end
            File.write("rust-toolchain.toml", "[toolchain]\nchannel = \"user-choice\"\n")
            expect_error("explicitly selected") { RustyRuby::Setup.new(output: output).run(yes: true, repl: false) }
            File.delete("rust-toolchain.toml")
            with_environment("FAKE_INSTALL_FAIL" => "1") do
              expect_error("rustup failed") { RustyRuby::Setup.new(output: output).run(yes: true, repl: false) }
            end
            raise "failed install saved preference" if File.exist?(RustyRuby::Toolchain.new.preference_file)
            out, err, status = Open3.capture3(RUBY, CLI, "setup", "--yes", "--no-repl")
            raise "unattended setup failed: #{out}#{err}" unless status.success? && err.include?("Ready:")
          end
        end
      end
    end
    puts "Setup simulation: doctor, consent/decline, bootstrap flags, idempotence, missing PATH, failures, and explicit toolchain preservation passed."
  end
end

SetupChecks.verify
