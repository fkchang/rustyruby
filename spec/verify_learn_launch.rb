require "fileutils"
require "io/console"
require "open3"
require "pty"
require "rbconfig"
require "tmpdir"
require "timeout"

root = File.expand_path("..", __dir__)
cli = File.join(root, "bin/rustyrb")
package = File.join(root, "packages/rustyruby-learn")
artifacts = File.join(root, "target/learning-app/integration")
FileUtils.mkdir_p(artifacts)
env = {"R2R_LEARN_CACHE" => File.join(artifacts, "cache"),
       "PATH" => "#{File.dirname(RbConfig.ruby)}:#{ENV.fetch('PATH')}"}

def check(value, message)
  raise message unless value
end

def invoke(env, *args, cwd: Dir.pwd)
  Open3.capture3(env, RbConfig.ruby, *args, chdir: cwd)
end

def paths(output)
  output.lines.to_h { |line| line.chomp.split("=", 2) }
end

def install_local_gem(directory, name, version, destination, artifacts)
  gem_file = File.join(artifacts, "#{name}-#{version}.gem")
  _out, error, status = Open3.capture3(RbConfig.ruby, "-S", "gem", "build",
    "#{name}.gemspec", "--output", gem_file, chdir: directory)
  check(status.success?, "#{name} gem build failed: #{error}")
  _out, error, status = Open3.capture3(RbConfig.ruby, "-S", "gem", "install", "--local",
    "--ignore-dependencies", "--no-document", "--install-dir", destination, gem_file)
  check(status.success?, "#{name} local gem install failed: #{error}")
end

Dir.mktmpdir("learn-launch-outside-") do |outside|
  help, error, status = invoke(env, cli, "examples", "--help", cwd: outside)
  check(status.success? && help.include?("--build-only") && error.empty?, "examples help failed")
  bad, error, status = invoke(env, cli, "examples", "--ui", "bad", cwd: outside)
  check(!status.success? && error.include?("bad") && bad.empty?, "invalid UI was accepted")
  _out, error, status = invoke(env, cli, "examples", "--ui", "tui", "--ui", "desktop", cwd: outside)
  check(!status.success? && error.include?("more than once"), "duplicate UI option was accepted")
  _out, error, status = invoke(env.merge("RUSTUP_TOOLCHAIN" => "1.98.1"), cli,
    "examples", "--ui", "desktop", "--build-only", cwd: outside)
  check(!status.success? && error.include?("require Rust 1.100.1"),
    "explicit incompatible desktop toolchain was accepted")
  Dir.mktmpdir("learn-no-tools-") do |empty_cargo|
    no_tools = env.merge("PATH" => File.dirname(RbConfig.ruby), "CARGO_HOME" => empty_cargo)
    _out, error, status = invoke(no_tools, cli, "examples", "--build-only", cwd: outside)
    check(!status.success? && error.include?("native build tools unavailable"),
      "missing native tools were not reported")
  end

  tui, error, status = invoke(env, cli, "examples", "--build-only", cwd: outside)
  check(status.success?, "TUI build failed: #{error}")
  terminal = paths(tui)
  check(terminal.fetch("ROOT") == package && terminal.fetch("RUSTYRB") == cli,
    "source checkout resolved wrong paths")
  check(File.executable?(terminal.fetch("CORE")) && File.executable?(terminal.fetch("UI")),
    "native TUI artifacts are missing")
  repeated, error, status = invoke(env, cli, "examples", "--build-only", cwd: outside)
  check(status.success? && paths(repeated) == terminal, "repeat launch missed cache: #{error}")

  probe = File.join(outside, "probe")
  FileUtils.mkdir_p(probe)
  receipt = File.join(probe, "environment.txt")
  File.write(File.join(probe, "learn-tui"), <<~RUBY)
    #!/usr/bin/env ruby
    File.write(#{receipt.inspect}, [RUBY_VERSION, ENV.fetch("PATH"),
      ENV.fetch("GEM_HOME"), ENV.fetch("GEM_PATH"), ARGV.join("|")].join("\n"))
  RUBY
  FileUtils.chmod(0o755, File.join(probe, "learn-tui"))
  cargo_home = ENV.fetch("CARGO_HOME", File.join(Dir.home, ".cargo"))
  launch_probe = <<~RUBY
    require #{File.join(root, "lib/rustyruby/commands.rb").inspect}
    require #{File.join(root, "lib/rustyruby/learning.rb").inspect}
    ENV["PATH"] = "/usr/bin:/bin"
    ENV["CARGO_HOME"] = #{cargo_home.inspect}
    ENV["GEM_HOME"] = "learn-gem-home"
    ENV["GEM_PATH"] = "learn-gem-path"
    ENV["R2R_LEARN_COMPILER"] = #{cli.inspect}
    RustyRuby::Learning.define_singleton_method(:build_artifacts) do |_package, _ui, rebuild:|
      [#{terminal.fetch("CORE").inspect}, #{probe.inspect}]
    end
    RustyRuby::Learning.call([])
  RUBY
  output, error, status = Open3.capture3(RbConfig.ruby, "-e", launch_probe, chdir: outside)
  check(status.success? && output.empty? && error.empty?, "native launch environment probe failed: #{error}")
  version, path, gem_home, gem_path, arguments = File.readlines(receipt, chomp: true)
  check(version == RUBY_VERSION && path.split(File::PATH_SEPARATOR).first == File.dirname(RbConfig.ruby) &&
    path.split(File::PATH_SEPARATOR).include?(File.join(cargo_home, "bin")) &&
    gem_home == "learn-gem-home" && gem_path == "learn-gem-path" &&
    arguments == [terminal.fetch("CORE"), package, cli].join("|"),
    "native shell lost selected Ruby, Cargo tools, gem environment, or argv")

  compiler_receipt = File.join(outside, "compiler-ruby.txt")
  compiler_probe = File.join(outside, "compiler-probe")
  File.write(compiler_probe, <<~RUBY)
    #!/usr/bin/env ruby
    File.write(#{compiler_receipt.inspect}, RUBY_VERSION)
    puts "Hello from RustyRuby"
  RUBY
  FileUtils.chmod(0o755, compiler_probe)
  PTY.spawn(env.merge("TERM" => "xterm-256color", "PATH" => "/usr/bin:/bin",
    "CARGO_HOME" => cargo_home, "R2R_LEARN_COMPILER" => compiler_probe), RbConfig.ruby, cli, "examples",
    chdir: outside) do |reader, writer, pid|
    reader.winsize = [26, 90]
    transcript = +"".b
    sent_run = false
    sent_quit = false
    finished = false
    reaped = false
    begin
      Timeout.timeout(15) do
        loop do
          if IO.select([reader], nil, nil, 0.1)
            begin
              transcript << reader.read_nonblock(16_384)
            rescue EOFError, Errno::EIO
            end
          end
          if !sent_run && transcript.include?("Hello") && transcript.include?("\e[?1049h")
            writer.write("r")
            sent_run = true
          end
          if sent_run && !sent_quit && transcript.include?("passed (exit")
            writer.write("q")
            sent_quit = true
          end
          if Process.waitpid(pid, Process::WNOHANG)
            reaped = true
            finished = $?.success?
            break
          end
        end
      end
    ensure
      unless reaped
        begin
          Process.kill("KILL", pid)
          Process.wait(pid)
        rescue Errno::ESRCH, Errno::ECHILD
        end
      end
    end
    check(finished && sent_quit && transcript.include?("\e[?1049l") &&
      File.read(compiler_receipt) == RUBY_VERSION,
      "source CLI did not run the native action with the selected Ruby and close")
  end

  desktop, error, status = invoke(env.merge("LEARN_GPUI_TARGET_DIR" =>
    ENV.fetch("LEARN_GPUI_TARGET_DIR", File.join(root, "target/learning-app/integration/gpui-target"))),
    cli, "examples", "--ui", "desktop", "--build-only", cwd: outside)
  check(status.success?, "desktop build failed: #{error}")
  graphic = paths(desktop)
  check(graphic.fetch("CORE") == terminal.fetch("CORE"), "shells received different core paths")
  check(File.executable?(graphic.fetch("UI")), "native desktop executable is missing")
  check(graphic.fetch("ROOT") == terminal.fetch("ROOT") &&
    graphic.fetch("RUSTYRB") == terminal.fetch("RUSTYRB"), "shell launch arguments differ")
  restricted = env.merge("PATH" => "/usr/bin:/bin", "CARGO_HOME" => cargo_home,
    "LEARN_GPUI_TARGET_DIR" => ENV.fetch("LEARN_GPUI_TARGET_DIR",
      File.join(root, "target/learning-app/integration/gpui-target")))
  rebuilt, notice, status = invoke(restricted, cli, "examples", "--ui", "desktop",
    "--build-only", "--rebuild", cwd: outside)
  check(status.success? && paths(rebuilt) == graphic &&
    notice.include?("Building native examples core") &&
    notice.include?("Building native examples desktop"),
    "Cargo-home-only desktop rebuild or build-start notice failed: #{notice}")

  catalog, error, status = Open3.capture3(terminal.fetch("CORE"), "catalog",
    terminal.fetch("ROOT"), "", terminal.fetch("RUSTYRB"))
  check(status.success? && error.empty? && catalog.lines.count { |line| line.start_with?("item\t") } == 3,
    "compiled core catalog failed")
  native, error, status = Open3.capture3(terminal.fetch("CORE"), "check",
    terminal.fetch("ROOT"), "native-spec", terminal.fetch("RUSTYRB"))
  check(status.success? && native.include?("output\tNative arithmetic\n") &&
    native.include?("output\t  adds two values\n") && native.include?("result\tpassed\t0\n"),
    "documentation style native spec failed: #{native}#{error}")
end

Dir.mktmpdir("learn-installed-") do |outside|
  install_local_gem(package, "rustyruby-learn", "0.1.0", outside, artifacts)
  installed = File.join(outside, "gems/rustyruby-learn-0.1.0")
  %w[LICENSE core.rb examples/native_spec.rb ui/tui/main.rb ui/gpui/window.rs
    rustyruby/bindings/learn_tui.rb rustyruby/bindings/learn_gpui.rb].each do |file|
    check(File.file?(File.join(installed, file)), "gem omitted #{file}")
  end
  helper = File.join(outside, "lib/rustyruby/learning.rb")
  FileUtils.mkdir_p(File.dirname(helper))
  FileUtils.cp(File.join(root, "lib/rustyruby/learning.rb"), helper)
  resolved, error, status = Open3.capture3({"GEM_PATH" => outside}, RbConfig.ruby,
    "-r", helper, "-e", "print RustyRuby::Learning.package_root")
  check(status.success? && File.realpath(resolved) == File.realpath(installed),
    "installed package discovery failed: #{resolved.inspect} #{error}")
  empty_gems = File.join(outside, "empty-gems")
  FileUtils.mkdir_p(empty_gems)
  _out, error, status = Open3.capture3({"GEM_PATH" => empty_gems}, RbConfig.ruby,
    "-r", helper, "-e", "RustyRuby::Learning.package_root")
  check(!status.success? && error.include?("install rustyruby-learn"),
    "missing learning package lacked an install instruction")

  install_local_gem(root, "rustyruby", "0.0.1", outside, artifacts)
  %w[rustyruby-process-stream rustyruby-ratatui rustyruby-gpui].each do |name|
    install_local_gem(File.join(root, "packages", name), name, "0.1.0", outside, artifacts)
  end
  installed_cli = File.join(outside, "bin/rustyrb")
  installed_env = env.merge("GEM_PATH" => [outside, ENV["GEM_PATH"]].compact.join(File::PATH_SEPARATOR))
  installed_output, error, status = invoke(installed_env, installed_cli, "examples",
    "--build-only", cwd: outside)
  check(status.success?, "installed rustyrb examples failed: #{error}")
  installed_paths = paths(installed_output)
  check(File.realpath(installed_paths.fetch("ROOT")) == File.realpath(installed) &&
    installed_paths.fetch("RUSTYRB") == installed_cli &&
    File.executable?(installed_paths.fetch("CORE")) &&
    File.executable?(installed_paths.fetch("UI")), "installed entrypoint paths are invalid")
  installed_desktop, error, status = invoke(installed_env.merge("LEARN_GPUI_TARGET_DIR" =>
    ENV.fetch("LEARN_GPUI_TARGET_DIR", File.join(artifacts, "gpui-target"))),
    installed_cli, "examples", "--ui", "desktop", "--build-only", cwd: outside)
  check(status.success?, "installed desktop build failed: #{error}")
  installed_graphic = paths(installed_desktop)
  check(installed_graphic.fetch("CORE") == installed_paths.fetch("CORE") &&
    File.executable?(installed_graphic.fetch("UI")),
    "installed shells did not share one native core")
end

puts "Learn launcher: help, cache, shared core, both native artifacts, spec output and installed package passed."
