require "fileutils"
require "io/console"
require "open3"
require "pty"
require "rbconfig"
require "tmpdir"
require "timeout"

ROOT = File.expand_path("..", __dir__)
PACKAGE = ENV.fetch("R2R_LEARN_ROOT", File.join(ROOT, "packages/rustyruby-learn"))
CORE_SOURCE = File.join(ROOT, "packages/rustyruby-learn/core.rb")
TUI_SOURCE = File.join(ROOT, "packages/rustyruby-learn/ui/tui/main.rb")
PROCESS_BINDING = File.join(ROOT, "packages/rustyruby-process-stream/rustyruby/bindings/process_stream.rb")
TUI_BINDING = File.join(ROOT, "packages/rustyruby-learn/rustyruby/bindings/learn_tui.rb")
CLI = ENV.fetch("R2R_LEARN_COMPILER", File.join(ROOT, "bin/rustyrb"))

def check(value, message)
  raise message unless value
end

def build(source, destination, bindings)
  output, error, status = Open3.capture3(RbConfig.ruby, CLI, "build", "--force",
    *bindings.flat_map { |binding| ["--plugin", binding] }, source, "--out", destination)
  check(status.success?, "build failed: #{output}#{error}")
end

def session(binary, core, compiler, rows: 26, columns: 90)
  output = +"".b
  PTY.spawn({ "TERM" => "xterm-256color" }, binary, core, PACKAGE, compiler) do |reader, writer, pid|
    reader.winsize = [rows, columns]
    begin
      yield(writer, output, reader, pid)
      Timeout.timeout(15) do
        until Process.waitpid(pid, Process::WNOHANG)
          if IO.select([reader], nil, nil, 0.1)
            begin
              output << reader.read_nonblock(16384)
            rescue EOFError, Errno::EIO
            end
          end
        end
      end
      begin
        loop { output << reader.read_nonblock(16384) }
      rescue EOFError, Errno::EIO
        # A PTY reports EIO at EOF on some systems.
      end
    ensure
      begin
        Process.kill("KILL", pid)
      rescue Errno::ESRCH
      end
      begin
        Process.wait(pid)
      rescue Errno::ECHILD
      end
    end
  end
  check(output.include?("\e[?1049l"), "terminal alternate screen not restored")
  output
end

def until_text(reader, output, text, timeout: 12)
  Timeout.timeout(timeout) do
    until output.include?(text.b)
      ready = IO.select([reader], nil, nil, 0.1)
      output << reader.read_nonblock(16384) if ready
    end
  end
rescue Timeout::Error
  matches = output.scan(/.{0,45}(?:passed|Check|failed|error).{0,90}/m).last(8)
  raise "timed out waiting for #{text.inspect}; PTY matches: #{matches.inspect}"
end

def until_count(reader, output, text, count, timeout: 45)
  Timeout.timeout(timeout) do
    until output.scan(text).length >= count
      output << reader.read_nonblock(16384) if IO.select([reader], nil, nil, 0.1)
    end
  end
rescue Timeout::Error
  raise "timed out waiting for #{count} copies of #{text.inspect}; saw #{output.scan(text).length}"
end

Dir.mktmpdir("rustyruby-learn-tui-") do |directory|
  core = ENV.fetch("R2R_LEARN_CORE", File.join(directory, "learn-core"))
  tui = File.join(directory, "learn-tui")
  build(CORE_SOURCE, core, [PROCESS_BINDING]) unless ENV.key?("R2R_LEARN_CORE")
  build(TUI_SOURCE, tui, [TUI_BINDING])

  visible = session(tui, core, CLI) do |input, output, reader, _pid|
    until_text(reader, output, "Hello")
    input.write("\e[B")
    until_text(reader, output, "shouted")
    input.write("\e[B")
    until_text(reader, output, "minitest/autorun")
    input.write("q")
  end
  check(visible.include?("Hello") && visible.include?("Collection") &&
    visible.include?("describe/it"), "catalog or source selection missing")
  check(visible.include?("#\tA string collection"), "source payload lost tab")

  fake_core = File.join(directory, "fake-core")
  File.write(fake_core, <<~'SH')
    #!/bin/sh
    case "$1:$3" in
      catalog:*) printf 'item\thello\tHello\trun\nitem\ttransform\tCollection transformation\trun\n' ;;
      select:hello) printf 'selected\thello\n' ;;
      select:transform) printf 'error\tselection denied\n' ;;
      source:hello) printf 'source\tputs "ok"\n' ;;
    esac
  SH
  FileUtils.chmod(0o755, fake_core)
  selection_error = session(tui, fake_core, CLI) do |input, output, reader, _pid|
    until_text(reader, output, "puts")
    input.write("\e[B")
    until_text(reader, output, "denied")
    input.write("q")
  end
  check(selection_error.include?("denied"), "select error not visible")

  File.write(fake_core, <<~'SH')
    #!/bin/sh
    case "$1:$3" in
      catalog:*) printf 'item\thello\tHello\trun\nitem\ttransform\tCollection transformation\trun\n' ;;
      select:*) printf 'selected\t%s\n' "$3" ;;
      source:hello) printf 'source\tputs "ok"\n' ;;
      source:transform) printf 'error\tsource denied\n' ;;
    esac
  SH
  source_error = session(tui, fake_core, CLI) do |input, output, reader, _pid|
    until_text(reader, output, "puts")
    input.write("\e[B")
    until_text(reader, output, "denied")
    input.write("q")
  end
  check(source_error.include?("denied"), "source error not visible")

  real = session(tui, core, CLI) do |input, output, reader, _pid|
    until_text(reader, output, "Hello")
    input.write("r")
    until_count(reader, output, "passed (exit", 1)
    sleep 0.25
    input.write("c")
    until_count(reader, output, "passed (exit", 2)
    input.write("q")
  end
  check(real.scan("passed (exit").length >= 2, "real Hello Run and Check results absent")

  native = session(tui, core, CLI) do |input, output, reader, _pid|
    until_text(reader, output, "Hello")
    input.write("\e[B")
    until_text(reader, output, "shouted")
    input.write("\e[B")
    until_text(reader, output, "minitest/autorun")
    input.write("c")
    until_count(reader, output, "passed (exit", 1)
    input.write("r")
    until_count(reader, output, "passed (exit", 2)
    input.write("q")
  end
  check(native.scan("passed (exit").length >= 2, "real native spec Run and Check results absent")

  missing = session(tui, core, File.join(directory, "missing-rustyrb")) do |input, output, reader, _pid|
    until_text(reader, output, "Hello")
    input.write("r")
    until_text(reader, output, "spawn_error")
    input.write("q")
  end
  check(missing.include?("spawn_error") && missing.include?("Cannot") &&
    missing.include?("compiler"), "missing compiler not visible")

  calls = File.join(directory, "calls")
  finished = File.join(directory, "finished")
  fake = File.join(directory, "fake-rustyrb")
  File.write(fake, "#!/bin/sh\nprintf 'a\\tb\\n'\nexit 7\n")
  FileUtils.chmod(0o755, fake)
  failure = session(tui, core, fake) do |input, output, reader, _pid|
    until_text(reader, output, "Hello")
    input.write("r")
    until_text(reader, output, "failed (exit")
    input.write("q")
  end
  check(failure.include?("a\tb"), "output payload lost tab")

  File.write(fake, "#!/bin/sh\nprintf 'call\\n' >> '#{calls}'\nsleep 1\nprintf 'Hello from RustyRuby\\n'\nprintf 'done\\n' > '#{finished}'\n")
  FileUtils.chmod(0o755, fake)
  deferred = session(tui, core, fake, rows: 12, columns: 42) do |input, output, reader, pid|
    until_text(reader, output, "Hello")
    sleep 0.25
    check(!File.exist?(calls), "redraw launched an action")
    input.write("rrc")
    until_text(reader, output, "Running")
    input.write("q")
    until_text(reader, output, "example…")
    check(Process.waitpid(pid, Process::WNOHANG).nil?, "quit exited before pending job")
  end
  check(File.read(calls).lines.length == 1, "duplicate action or redraw started extra jobs")
  check(File.exist?(finished), "quit orphaned pending job")
  check(deferred.include?("example…".b), "deferred quit not displayed")

  if (artifacts = ENV["R2R_LEARN_TUI_ARTIFACTS"])
    FileUtils.mkdir_p(artifacts)
    { "selection" => visible, "select-error" => selection_error,
      "source-error" => source_error, "hello-actions" => real,
      "native-spec-actions" => native, "missing-compiler" => missing,
      "failed-tabbed-output" => failure, "narrow-deferred-quit" => deferred }.each do |name, trace|
      File.binwrite(File.join(artifacts, "#{name}.pty"), trace)
    end
  end

  puts "Learn TUI: PTY catalog/source, real Run/Check, spawn error, duplicate and deferred quit, narrow terminal passed."
end
