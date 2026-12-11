require "fileutils"
require "open3"
require "rbconfig"
require "tmpdir"
require "timeout"

source = File.expand_path("..", __dir__)
root = ENV["R2R_PROCESS_WORK"] || Dir.mktmpdir("rustyruby-process-package-")
compiler = File.join(root, "compiler")
wrapper = File.join(root, "wrapper")
app = File.join(root, "app")
gems = File.join(root, "gems")
artifacts = File.join(root, "artifacts")
[compiler, wrapper, app, gems, artifacts].each { |path| FileUtils.mkdir_p(path) }

%w[lib bin LICENSE README.md rustyruby.gemspec].each do |path|
  FileUtils.cp_r(File.join(source, path), compiler)
end
FileUtils.mkdir_p(File.join(compiler, "docs"))
%w[for_llms installed-workflow differences-from-ruby runtime-errors-and-recovery result-model].each do |name|
  FileUtils.cp(File.join(source, "docs/#{name}.md"), File.join(compiler, "docs"))
end
FileUtils.cp_r(File.join(source, "packages/rustyruby-process-stream/."), wrapper)
FileUtils.cp_r(File.join(source, "examples/process_stream/."), app)
FileUtils.cp_r(File.join(source, "spec/fixtures/process_stream/."), app)
FileUtils.cp(File.join(source, "packages/rustyruby-process-stream/test/fixtures/child.rb"), app)

ruby = RbConfig.ruby
gem_command = File.join(File.dirname(ruby), "gem")
environment = {"GEM_HOME" => gems, "GEM_PATH" => gems, "RUBYLIB" => nil,
               "RUBYOPT" => nil, "BUNDLE_GEMFILE" => nil, "CARGO_NET_OFFLINE" => "true"}

run = lambda do |directory, env, *command|
  output, errors, status = Open3.capture3(env, *command, chdir: directory)
  raise "#{command.join(' ')} failed (#{status.exitstatus}):\n#{output}#{errors}" unless status.success?
  output
end

compiler_gem = File.join(artifacts, "rustyruby-0.0.1.gem")
wrapper_gem = File.join(artifacts, "rustyruby-process-stream-0.1.0.gem")
run.call(compiler, {}, ruby, gem_command, "build", "rustyruby.gemspec", "--output", compiler_gem)
run.call(wrapper, {}, ruby, gem_command, "build", "rustyruby-process-stream.gemspec", "--output", wrapper_gem)
installer = <<~'CODE'
  require "rubygems/installer"
  ARGV.each do |path|
    Gem::Installer.at(path, install_dir: ENV.fetch("GEM_HOME"),
      bin_dir: File.join(ENV.fetch("GEM_HOME"), "bin"),
      wrappers: true, ignore_dependencies: true).install
  end
CODE
run.call(root, environment, ruby, "-e", installer, compiler_gem, wrapper_gem)
run.call(app, environment, ruby, "-S", "bundle", "lock", "--local")
cli = File.join(gems, "bin/rustyrb")

%w[smoke wait_smoke cancel_smoke late_cancel_smoke env_smoke poll_smoke poll_latency spawn_smoke two_handles readme_example].each do |name|
  run.call(app, environment, ruby, cli, "build", "#{name}.rb", "--out", name)
end

fixture = File.join(app, "child.rb")
native = lambda do |name, *args, env: {}|
  run.call(app, environment.merge(env), File.join(app, name), *args)
end
check = lambda { |truth, message| raise message unless truth }

echo = native.call("smoke", "/bin/echo", "hello")
check.call(echo == "line:hello\nexit:0\n", "native echo output: #{echo.inspect}")
check.call(native.call("readme_example") == "hello\n", "README example native output")
check.call(run.call(app, environment, ruby, "readme_example.rb") == "hello\n", "README example CRuby output")
cruby = run.call(app, environment, ruby, "smoke.rb", "/bin/echo", "hello")
check.call(cruby == echo, "CRuby/native echo mismatch")
alternating = native.call("smoke", ruby, fixture, "alternating")
check.call(alternating == "line:out-one\nline:err-two\nline:last-without-newline\nexit:0\n",
  "merged output order/final line: #{alternating.inspect}")
check.call(native.call("smoke", ruby, fixture, "nonzero") == "line:problem\nexit:7\n", "nonzero exit")
check.call(native.call("smoke", ruby, fixture, "empty") == "exit:0\n", "empty output exit")
check.call(native.call("smoke", ruby, fixture, "signal") == "signal:15\n", "signal status")
check.call(native.call("smoke", ruby, fixture, "invalid_utf8").force_encoding(Encoding::UTF_8)
  .include?("line:\uFFFD\nexit:0"), "lossy UTF-8")

bad_executable = "missing; touch #{File.join(root, 'injected')}"
spawn_error = native.call("smoke", bad_executable)
check.call(spawn_error.start_with?("spawn_error:") && !File.exist?(File.join(root, "injected")), "spawn used shell")
check.call(native.call("spawn_smoke", bad_executable) == "spawn_error:-1\nclosed\nclosed\n",
  "spawn error was not terminal exactly once")

large = native.call("wait_smoke", ruby, fixture, "large")
check.call(large.include?("waited\nexit:0\nlines:8000\nfirst:line-0-") &&
  large.include?("last:line-7999-"), "wait lost buffered output")
started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
held = native.call("wait_smoke", ruby, fixture, "holding")
elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
check.call(held.include?("waited\nread_error:output pipe closed before EOF\nexit:0") && elapsed < 3,
  "held pipe blocked or hid read_error: #{held.inspect}, #{elapsed}s")
%w[alternating holding].each do |mode|
  latency = Timeout.timeout(5) { native.call("poll_latency", ruby, fixture, mode) }
  expected = mode == "holding" ? "slow:false\nread_error:true\n" : "slow:false\nread_error:false\n"
  check.call(latency == expected, "poll blocked during #{mode}: #{latency.inspect}")
end

check.call(native.call("two_handles", "/bin/echo").lines.sort == ["first:first\n", "second:second\n"], "two handles")
check.call(native.call("poll_smoke", ruby, fixture) == "kind:pending\nexit_code:-1\nfast:true\n", "poll was blocking")
Dir.mktmpdir("rustyruby-process-env-") do |directory|
  output = native.call("env_smoke", ruby, fixture, directory,
    env: {"BUNDLE_GEMFILE" => File.join(root, "foreign-Gemfile")})
  expected = ["cwd=#{File.realpath(directory)}", "arg=value with spaces", "token=present", "bundle=false", "stdin=true"]
  check.call(output.lines.map(&:chomp) == expected, "env/cwd/argv/stdin: #{output.inspect}")
end

wait_for_gone = lambda do |path|
  pid = Integer(File.read(path))
  deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 3
  loop do
    begin
      Process.kill(0, pid)
      raise "fake grandchild #{pid} survived" if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
      sleep 0.01
    rescue Errno::ESRCH
      break
    end
  end
end

Dir.mktmpdir("rustyruby-process-tree-") do |directory|
  pid_path = File.join(directory, "child.pid")
  output = native.call("cancel_smoke", ruby, fixture, pid_path)
  check.call(output == "signal:-1:15\nafter:closed\n", "group cancel: #{output.inspect}")
  wait_for_gone.call(pid_path)

  late_path = File.join(directory, "late.pid")
  output = native.call("late_cancel_smoke", ruby, fixture, late_path)
  check.call(output == "exit:0:-1\n", "late group cancel: #{output.inspect}")
  wait_for_gone.call(late_path)
end

double_import = File.join(app, "double_import.rb")
File.write(double_import, <<~RUBY)
  require "rustyruby/process_stream"
  rust_import "os_pipe::ProcessStream", as: :OtherStream
  first = ProcessStream.command("/bin/echo").arg("first").start
  second = OtherStream.command("/bin/echo").arg("second").start
  first.wait
  second.wait
  left = ""
  right = ""
  until left != "" && right != ""
    first_event = first.poll
    second_event = second.poll
    left = first_event.text if first_event.kind == "line"
    right = second_event.text if second_event.kind == "line"
  end
  puts left
  puts right
  first.close
  second.close
RUBY
emitted = run.call(app, environment, ruby, cli, "emit", "double_import.rb")
check.call(emitted.scan("pub mod r2r_process_stream").length == 1, "surface helper emitted more than once")
run.call(app, environment, ruby, cli, "build", "double_import.rb", "--out", "double_import")
check.call(native.call("double_import") == "first\nsecond\n", "double native import")

puts "Installed process package and fake-child lifecycle verification passed: #{root}"
