require "tmpdir"
require "fileutils"
require "rbconfig"
require "json"
require_relative "../lib/rustyruby/repl_environment"

module ReplEnvironmentChecks
  def self.script(path, body)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, "#!#{RbConfig.ruby}\n#{body}\n")
    FileUtils.chmod(0755, path)
  end

  def self.with_env(values)
    saved = values.to_h { |name, _| [name, ENV[name]] }
    values.each { |name, value| value ? ENV[name] = value : ENV.delete(name) }
    yield
  ensure
    saved.each { |name, value| value ? ENV[name] = value : ENV.delete(name) }
  end

  def self.verify
    Dir.mktmpdir("rustyrb-repl-discovery-") do |root|
      shim = File.join(root, "cargo/bin")
      installed = File.join(root, "installed")
      checkout = File.join(root, "checkout")
      FileUtils.mkdir_p([shim, checkout])
      File.write(File.join(checkout, "rustyruby.gemspec"), "fixture")
      %w[1.94.0 1.98.1].each do |version|
        bin = File.join(installed, version, "bin")
        sysroot = File.join(installed, version)
        FileUtils.mkdir_p(File.join(sysroot, "lib/rustlib/src/rust/library"))
        script(File.join(bin, "rustc"), <<~CODE)
          case ARGV
          when ["--version"] then puts "rustc #{version} (fixture)"
          when ["--print", "sysroot"] then puts #{sysroot.inspect}
          else abort "unexpected rustc call"
          end
        CODE
        script(File.join(bin, "cargo"), "abort 'unexpected cargo call' unless ARGV == ['--version']; puts 'cargo #{version} (fixture)'")
      end
      %w[rustc cargo].each do |binary|
        script(File.join(shim, binary), <<~CODE)
          version = ENV.fetch("RUSTUP_TOOLCHAIN", "1.94.0")
          exec(File.join(#{installed.inspect}, version, "bin", #{binary.inspect}), *ARGV)
        CODE
      end
      log = File.join(root, "rustup.log")
      script(File.join(shim, "rustup"), <<~CODE)
        File.open(#{log.inspect}, "a") { |file| file.puts ARGV.join(" ") }
        case ARGV
        when ["show", "active-toolchain"]
          puts ENV["FAKE_DIRECTORY_OVERRIDE"] ? "1.94.0 (directory override for fixture)" : "1.94.0 (default)"
        when ["toolchain", "list"]
          puts "1.94.0 (active, default)"
          puts "1.98.1"
        else
          abort "discovery tried a mutation" unless ARGV[0,2] == ["which", "--toolchain"] && %w[rustc cargo].include?(ARGV[3])
          puts File.join(#{installed.inspect}, ARGV[2], "bin", ARGV[3])
        end
      CODE
      backend = File.join(checkout, "reference/evcxr-tools/evcxr-v0.23.0-#{RustyRuby::ReplEnvironment.host_target}/evcxr")
      script(backend, "abort 'unexpected backend call' unless ARGV == ['--version']; puts 'evcxr 0.23.0'")
      with_env("PATH" => shim, "CARGO_HOME" => File.dirname(shim), "XDG_CONFIG_HOME" => File.join(root, "config"),
               "RUSTUP_TOOLCHAIN" => nil, "RUSTYRB_EVCXR" => nil, "RUSTYRUBY_EVCXR" => nil, "RUBY2RUST_EVCXR" => nil,
               "FAKE_DIRECTORY_OVERRIDE" => nil) do
        Dir.chdir(checkout) do
          resolve = ->(**options) { RustyRuby::ReplEnvironment.new(RustyRuby::Toolchain.new, checkout: checkout).resolve(**options) }
          choice = resolve.call
          raise "checkout backend not found" unless choice.executable == backend
          raise "compatible installed toolchain not selected" unless choice.rust_version == "1.98.1" && choice.environment["RUSTUP_TOOLCHAIN"] == "1.98.1"
          raise "ambient selection changed" if ENV.key?("RUSTUP_TOOLCHAIN")
          raise "automatic installation enabled" unless choice.environment["RUSTUP_AUTO_INSTALL"] == "0"
          raise "preferences written" if File.exist?(File.join(root, "config/rustyruby/toolchain.json"))

          path_backend = File.join(shim, "evcxr")
          script(path_backend, "puts 'evcxr 0.23.0'")
          raise "PATH precedence lost" unless resolve.call.executable == path_backend
          script(path_backend, "puts 'evcxr 0.24.0'")
          raise "compatible fallback not used" unless resolve.call.executable == backend
          managed = File.join(shim, "../rustyruby/evcxr-0.23.0/bin/evcxr")
          script(managed, "puts 'evcxr 0.23.0'")
          raise "managed backend not discovered" unless resolve.call.executable == File.expand_path(managed)
          File.delete(managed)
          begin
            resolve.call(executable: path_backend)
            raise "explicit incompatible backend ignored"
          rescue ArgumentError => error
            raise error.message unless error.message.include?("0.23.x is required")
          end
          with_env("RUSTYRB_EVCXR" => backend) do
            raise "backend override ignored" unless resolve.call.executable == backend
          end
          with_env("RUBY2RUST_EVCXR" => backend) do
            raise "legacy backend override ignored" unless resolve.call.executable == backend
            with_env("RUSTYRB_EVCXR" => path_backend) do
              begin
                resolve.call
                raise "legacy backend overrode canonical setting"
              rescue ArgumentError => error
                raise error.message unless error.message.include?("0.23.x is required")
              end
            end
          end
          with_env("RUSTUP_TOOLCHAIN" => "1.94.0") do
            begin
              resolve.call
              raise "explicit old toolchain overridden"
            rescue ArgumentError => error
              raise error.message unless error.message.include?("Selected Rust toolchain")
            end
          end
          preference = File.join(root, "config/rustyruby/toolchain.json")
          FileUtils.mkdir_p(File.dirname(preference))
          File.write(preference, JSON.generate(toolchain: "1.98.1"))
          with_env("FAKE_DIRECTORY_OVERRIDE" => "1") do
            begin
              resolve.call
              raise "directory override ignored"
            rescue ArgumentError => error
              raise error.message unless error.message.include?("directory override")
            end
          end
          raise "preference changed" unless JSON.parse(File.read(preference)).fetch("toolchain") == "1.98.1"
          File.delete(preference)
          File.write("rust-toolchain.toml", "[toolchain]\nchannel = \"1.94.0\"\n")
          begin
            resolve.call
            raise "project toolchain selection ignored"
          rescue ArgumentError => error
            raise error.message unless error.message.include?("rust-toolchain.toml")
          end
          File.delete("rust-toolchain.toml")
          FileUtils.rm_rf(File.join(installed, "1.98.1/lib/rustlib/src/rust/library"))
          begin
            resolve.call
            raise "toolchain without rust-src accepted"
          rescue ArgumentError => error
            raise error.message unless error.message.include?("rust-src")
          end
        end
      end
      raise "rustup mutated settings" if File.read(log).match?(/install|default|override set|component add/)
    end
    puts "REPL discovery: checkout/PATH/explicit backend precedence, installed Rust fallback, rust-src checks, and explicit/global selection preservation passed."
  end
end

ReplEnvironmentChecks.verify
