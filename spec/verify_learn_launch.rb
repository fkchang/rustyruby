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
expected_catalog_ids = nil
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
  outside = File.realpath(outside)
  workspace_argument = "learner workspace"
  workspace = File.join(outside, workspace_argument)
  xdg_data_home = File.join(outside, "data")
  help, error, status = invoke(env, cli, "examples", "--help", cwd: outside)
  check(status.success? && help.include?("--build-only") && help.include?("--workspace PATH") &&
    error.empty?, "examples help failed")
  bad, error, status = invoke(env, cli, "examples", "--ui", "bad", cwd: outside)
  check(!status.success? && error.include?("bad") && bad.empty?, "invalid UI was accepted")
  _out, error, status = invoke(env, cli, "examples", "--ui", "tui", "--ui", "desktop", cwd: outside)
  check(!status.success? && error.include?("more than once"), "duplicate UI option was accepted")
  _out, error, status = invoke(env, cli, "examples", "--workspace", workspace_argument,
    "--workspace=#{workspace_argument}", cwd: outside)
  check(!status.success? && error.include?("more than once"), "duplicate workspace option was accepted")
  _out, error, status = invoke(env, cli, "examples", "--workspace=", cwd: outside)
  check(!status.success? && error.include?("--workspace"), "empty workspace option was accepted")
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

  tui, error, status = invoke(env, cli, "examples", "--workspace", workspace_argument, "--build-only", cwd: outside)
  check(status.success?, "TUI build failed: #{error}")
  terminal = paths(tui)
  check(terminal.fetch("ROOT") == package && terminal.fetch("RUSTYRB") == cli &&
    terminal.fetch("WORKSPACE") == workspace && !File.exist?(workspace),
    "source checkout resolved wrong paths")
  check(File.executable?(terminal.fetch("CORE")) && File.executable?(terminal.fetch("UI")),
    "native TUI artifacts are missing")
  repeated, error, status = invoke(env.merge("XDG_DATA_HOME" => xdg_data_home),
    cli, "examples", "--build-only", cwd: outside)
  default_workspace = File.join(xdg_data_home, "rustyruby", "examples")
  check(status.success? && paths(repeated) == terminal.merge("WORKSPACE" => default_workspace) &&
    error.empty? && !File.exist?(default_workspace), "workspace default or cache reuse failed: #{error}")
  ["", "relative-data"].each do |value|
    default, error, status = Open3.capture3({"HOME" => outside, "XDG_DATA_HOME" => value},
      RbConfig.ruby, "-r", File.join(root, "lib/rustyruby/learning.rb"),
      "-e", "print RustyRuby::Learning.default_workspace", chdir: outside)
    check(status.success? && default == File.join(outside, ".local/share/rustyruby/examples"),
      "workspace home fallback failed: #{error}")
  end

  probe = File.join(outside, "probe")
  FileUtils.mkdir_p(probe)
  receipt = File.join(probe, "environment.txt")
  File.write(File.join(probe, "learn-tui"), <<~RUBY)
    #!/usr/bin/env ruby
    File.write(#{receipt.inspect}, [RUBY_VERSION, ENV.fetch("PATH"),
      ENV.fetch("GEM_HOME"), ENV.fetch("GEM_PATH"), *ARGV].join("\n"))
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
    RustyRuby::Learning.call(["--workspace", #{workspace_argument.inspect}])
  RUBY
  output, error, status = Open3.capture3(RbConfig.ruby, "-e", launch_probe, chdir: outside)
  check(status.success? && output.empty? && error.empty?, "native launch environment probe failed: #{error}")
  version, path, gem_home, gem_path, *arguments = File.readlines(receipt, chomp: true)
  check(version == RUBY_VERSION && path.split(File::PATH_SEPARATOR).first == File.dirname(RbConfig.ruby) &&
    path.split(File::PATH_SEPARATOR).include?(File.join(cargo_home, "bin")) &&
    gem_home == "learn-gem-home" && gem_path == "learn-gem-path" &&
    arguments == [terminal.fetch("CORE"), package, cli, workspace],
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
    "--workspace", workspace,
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
      File.read(compiler_receipt) == RUBY_VERSION && File.file?(File.join(workspace, "hello.rb")),
      "source CLI did not run the native action with the selected Ruby and close")
  end

  desktop, error, status = invoke(env.merge("LEARN_GPUI_TARGET_DIR" =>
    ENV.fetch("LEARN_GPUI_TARGET_DIR", File.join(root, "target/learning-app/integration/gpui-target"))),
    cli, "examples", "--ui", "desktop", "--workspace", workspace_argument, "--build-only", cwd: outside)
  check(status.success?, "desktop build failed: #{error}")
  graphic = paths(desktop)
  check(graphic.fetch("CORE") == terminal.fetch("CORE"), "shells received different core paths")
  check(File.executable?(graphic.fetch("UI")), "native desktop executable is missing")
  check(graphic.fetch("ROOT") == terminal.fetch("ROOT") &&
    graphic.fetch("RUSTYRB") == terminal.fetch("RUSTYRB") &&
    graphic.fetch("WORKSPACE") == terminal.fetch("WORKSPACE"), "shell launch arguments differ")
  restricted = env.merge("PATH" => "/usr/bin:/bin", "CARGO_HOME" => cargo_home,
    "LEARN_GPUI_TARGET_DIR" => ENV.fetch("LEARN_GPUI_TARGET_DIR",
      File.join(root, "target/learning-app/integration/gpui-target")))
  rebuilt, notice, status = invoke(restricted, cli, "examples", "--ui", "desktop",
    "--workspace", workspace, "--build-only", "--rebuild", cwd: outside)
  check(status.success? && paths(rebuilt) == graphic &&
    notice.include?("Building native examples core") &&
    notice.include?("Building native examples desktop"),
    "Cargo-home-only desktop rebuild or build-start notice failed: #{notice}")

  catalog, error, status = Open3.capture3(terminal.fetch("CORE"), "catalog",
    terminal.fetch("ROOT"), "", terminal.fetch("RUSTYRB"), workspace, "", "", "")
  expected_catalog_ids = catalog.lines.grep(/^item\t/).map { |line| line.split("\t")[1] }
  check(status.success? && error.empty? && catalog.start_with?("version\t2\n") &&
    expected_catalog_ids.include?("struct-records") &&
    catalog.lines.count { |line| line.start_with?("category\t") } == expected_catalog_ids.size,
    "compiled core catalog failed")
end

Dir.mktmpdir("learn-installed-") do |outside|
  outside = File.realpath(outside)
  install_local_gem(package, "rustyruby-learn", "0.1.0", outside, artifacts)
  installed = File.join(outside, "gems/rustyruby-learn-0.1.0")
  %w[LICENSE CONTRACT.md core.rb examples/native_spec.rb examples/hello_exercise.rb
    examples/aggregation.rb examples/optional.rb examples/results.rb examples/parallel.rb
    examples/raw_spec.rb examples/interop.rb examples/lessons_plugin.rb ui/tui/main.rb
    ui/gpui/window.rs rustyruby/bindings/learn_tui.rb rustyruby/bindings/learn_gpui.rb
    rustyruby/bindings/learn_workspace.rb rustyruby/bindings/_learn_workspace.rs
    rustyruby/bindings/learn_tui_editor.rb].each do |file|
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
  workspace = File.join(outside, "learner workspace")
  installed_output, error, status = invoke(installed_env, installed_cli, "examples",
    "--workspace", workspace, "--build-only", cwd: outside)
  check(status.success?, "installed rustyrb examples failed: #{error}")
  installed_paths = paths(installed_output)
  check(File.realpath(installed_paths.fetch("ROOT")) == File.realpath(installed) &&
    installed_paths.fetch("RUSTYRB") == installed_cli &&
    installed_paths.fetch("WORKSPACE") == workspace && !File.exist?(workspace) &&
    File.executable?(installed_paths.fetch("CORE")) &&
    File.executable?(installed_paths.fetch("UI")), "installed entrypoint paths are invalid")
  installed_catalog, error, status = Open3.capture3(installed_paths.fetch("CORE"), "catalog",
    installed, "", installed_cli, workspace, "", "", "")
  check(status.success? && error.empty? &&
    installed_catalog.lines.grep(/^item\t/).map { |line| line.split("\t")[1] } == expected_catalog_ids &&
    installed_catalog.include?("category\tinterop\tRust interop\n"),
    "installed compiled catalog omitted lessons")
  installed_catalog.lines.grep(/^category\t.*\tRuby idioms$/).each do |line|
    id = line.split("\t")[1]
    opened, error, status = Open3.capture3(installed_paths.fetch("CORE"), "open",
      installed, id, installed_cli, workspace, "", "", "")
    check(status.success? && opened.include?("source64\t"), "installed #{id} failed to open: #{error}")
  end
  installed_desktop, error, status = invoke(installed_env.merge("LEARN_GPUI_TARGET_DIR" =>
    ENV.fetch("LEARN_GPUI_TARGET_DIR", File.join(artifacts, "gpui-target"))),
    installed_cli, "examples", "--ui", "desktop", "--workspace", workspace, "--build-only", cwd: outside)
  check(status.success?, "installed desktop build failed: #{error}")
  installed_graphic = paths(installed_desktop)
  check(installed_graphic.fetch("CORE") == installed_paths.fetch("CORE") &&
    installed_graphic.fetch("WORKSPACE") == workspace &&
    File.executable?(installed_graphic.fetch("UI")),
    "installed shells did not share one native core")

  {"university" => ["tui", installed_paths], "tutorial" => ["desktop", installed_graphic]}.each do |command, (ui, artifacts_for_ui)|
    output, error, status = invoke(installed_env, installed_cli, command, "--ui", ui,
      "--workspace", workspace, "--build-only", cwd: outside)
    check(status.success? && paths(output) == artifacts_for_ui.merge("MODE" => "university"),
      "installed #{command} did not reuse the #{ui} browser and shared core: #{error}")
  end
  course, error, status = Open3.capture3(installed_paths.fetch("CORE"), "catalog",
    installed, "university", installed_cli, workspace, "", "", "")
  steps = course.lines.grep(/^lesson\t/).map { |line| line.split("\t")[1] }
  check(status.success? && steps.size == 5 && course.include?("progress\t#{steps.first}\t-\n"),
    "installed University catalog or initial progress missing: #{error}")
  steps.each do |step|
    lesson, error, status = Open3.capture3(installed_paths.fetch("CORE"), "open",
      installed, step, installed_cli, workspace, "", "", "")
    check(status.success? && lesson.include?("instruction\t") && lesson.include?("expected64\t"),
      "installed University lesson #{step} could not open: #{error}")
  end

  workspace_helper = File.join(installed, "rustyruby/bindings/_learn_workspace.rs")
  File.open(workspace_helper, "a") { |file| file.puts "// Cache fingerprint test" }
  changed, error, status = invoke(installed_env, installed_cli, "examples",
    "--workspace", workspace, "--build-only", cwd: outside)
  check(status.success? && paths(changed).fetch("CORE") != installed_paths.fetch("CORE") &&
    paths(changed).fetch("UI") != installed_paths.fetch("UI"),
    "workspace helper did not invalidate core and TUI builds: #{error}")
end

puts "Learn launcher: workspace, cache, shared v2 core, native launch and installed package passed."
