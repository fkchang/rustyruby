require "fileutils"
require "io/console"
require "open3"
require "pty"
require "rbconfig"
require "tmpdir"
require "timeout"

ROOT = File.expand_path("..", __dir__)
PACKAGE = ENV.fetch("R2R_LEARN_ROOT", File.join(ROOT, "packages/rustyruby-learn"))
CLI = ENV.fetch("R2R_LEARN_COMPILER", File.join(ROOT, "bin/rustyrb"))
CORE_SOURCE = File.join(ROOT, "packages/rustyruby-learn/core.rb")
TUI_SOURCE = File.join(ROOT, "packages/rustyruby-learn/ui/tui/main.rb")
PROCESS_BINDING = File.join(ROOT, "packages/rustyruby-process-stream/rustyruby/bindings/process_stream.rb")
WORKSPACE_BINDING = File.join(ROOT, "packages/rustyruby-learn/rustyruby/bindings/learn_workspace.rb")
TUI_BINDING = File.join(ROOT, "packages/rustyruby-learn/rustyruby/bindings/learn_tui.rb")

def check(value, message)
  raise message unless value
end

def build(source, destination, bindings)
  output, error, status = Open3.capture3(RbConfig.ruby, CLI, "build", "--force",
    *bindings.flat_map { |binding| ["--plugin", binding] }, source, "--out", destination)
  check(status.success?, "build failed: #{output}#{error}")
end

def wait_for(reader, output, timeout: 20)
  Timeout.timeout(timeout) do
    until yield
      output << reader.read_nonblock(16384) if IO.select([reader], nil, nil, 0.1)
    end
  end
rescue Timeout::Error
  matches = output.scan(/.{0,30}(?:Error|Saved|Running|passed|failed|conflict|Restore|Unsaved).{0,60}/m).last(8)
  raise "PTY wait timed out; recent states: #{matches.inspect}"
end

def wait_text(reader, output, text, timeout: 20)
  wait_for(reader, output, timeout: timeout) { output.include?(text.b) }
end

def session(binary, core, compiler, workspace, rows: 26, columns: 90, env: {})
  output = +"".b
  PTY.spawn({ "TERM" => "xterm-256color", "NO_COLOR" => nil }.merge(env), binary, core, PACKAGE, compiler, workspace) do |reader, writer, pid|
    reader.winsize = [rows, columns]
    begin
      yield(writer, output, reader, pid)
      Timeout.timeout(20) do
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
      end
    ensure
      begin
        Process.kill("KILL", pid)
      rescue Errno::ESRCH
      end
      begin
        Timeout.timeout(2) { Process.wait(pid) }
      rescue Errno::ECHILD, Timeout::Error
        Process.detach(pid) rescue Errno::ECHILD
      end
    end
  end
  check(output.include?("\e[?1049l"), "terminal did not leave alternate screen")
  output
end

def open_revision(core, workspace, id)
  output, error, status = Open3.capture3(core, "open", PACKAGE, id, CLI, workspace, "", "", "")
  check(status.success?, "open failed: #{output} #{error}")
  output[/^revision\t([0-9a-f]{64})$/, 1]
end

Dir.mktmpdir("rustyruby-learn-edit-tui-") do |directory|
  core = ENV.fetch("R2R_LEARN_CORE", File.join(directory, "learn-core"))
  tui = File.join(directory, "learn-tui")
  build(CORE_SOURCE, core, [PROCESS_BINDING, WORKSPACE_BINDING]) unless ENV.key?("R2R_LEARN_CORE")
  build(TUI_SOURCE, tui, [TUI_BINDING])

  workspace = File.join(directory, "working-copies")
  fixture = File.binread(File.join(PACKAGE, "examples/hello.rb"))
  edited = session(tui, core, CLI, workspace) do |input, output, reader, _pid|
    wait_text(reader, output, "greeting")
    input.write("e")
    wait_text(reader, output, "INSERT")
    input.write("\e[200~# café\tこんにちは\n# \e[201~")
    input.write("rcq\r")
    input.write("\x13") # Ctrl-S
    wait_for(reader, output) do
      File.exist?(File.join(workspace, "hello.rb")) &&
        File.binread(File.join(workspace, "hello.rb")).include?("# rcq\n".b)
    end
    input.write("\e")
    sleep 0.2
    input.write("r")
    wait_text(reader, output, "passed", timeout: 45)
    input.write("q")
  end
  copy = File.binread(File.join(workspace, "hello.rb"))
  check(copy.start_with?("# café\tこんにちは\n# rcq\n".b), "paste or printable r/c/q lost")
  check(File.binread(File.join(PACKAGE, "examples/hello.rb")) == fixture, "fixture modified")
  check(edited.include?("\e[38;2;"), "same-pane syntax highlight absent")

  dirty_workspace = File.join(directory, "dirty-copies")
  dirty = session(tui, core, CLI, dirty_workspace) do |input, output, reader, _pid|
    wait_text(reader, output, "Hello")
    input.write("e")
    wait_text(reader, output, "INSERT")
    input.write("#")
    input.write("\e")
    sleep 0.2
    input.write("\e[B")
    wait_text(reader, output, "Unsaved")
    input.write("c")
    input.write("\e[B")
    wait_text(reader, output, "Discard")
    input.write("d")
    wait_text(reader, output, "shouted")
    input.write("e")
    sleep 0.2
    input.write("#")
    input.write("\x13")
    wait_for(reader, output) do
      File.exist?(File.join(dirty_workspace, "transform.rb")) &&
        File.binread(File.join(dirty_workspace, "transform.rb")).start_with?("#".b)
    end
    input.write("\e")
    sleep 0.2
    input.write("x")
    wait_text(reader, output, "shipped original")
    input.write("n")
    sleep 0.2
    check(File.binread(File.join(dirty_workspace, "transform.rb")).start_with?("#".b),
      "cancelled reset changed working copy")
    input.write("x")
    input.write("y")
    wait_for(reader, output) do
      File.binread(File.join(dirty_workspace, "transform.rb")) ==
        File.binread(File.join(PACKAGE, "examples/transform.rb"))
    end
    input.write("q")
  end
  check(File.binread(File.join(dirty_workspace, "hello.rb")) == fixture,
    "discarded draft changed saved Hello copy")
  check(dirty.include?("Unsaved"), "dirty selection prompt absent")

  quit_workspace = File.join(directory, "quit-copies")
  quit_prompt = session(tui, core, CLI, quit_workspace) do |input, output, reader, _pid|
    wait_text(reader, output, "Hello")
    input.write("e")
    sleep 0.2
    input.write("#")
    wait_text(reader, output, "unsaved")
    input.write("\e")
    sleep 0.2
    input.write("q")
    wait_text(reader, output, "Unsaved")
    input.write("c")
    sleep 0.2
    input.write("q")
    input.write("d")
  end
  check(quit_prompt.include?("Unsaved") &&
    File.binread(File.join(quit_workspace, "hello.rb")) == fixture,
    "dirty quit discard changed saved copy")

  conflict_workspace = File.join(directory, "conflict-copies")
  conflict = session(tui, core, CLI, conflict_workspace) do |input, output, reader, _pid|
    wait_text(reader, output, "Hello")
    input.write("e")
    wait_text(reader, output, "INSERT")
    input.write("# draft")
    wait_text(reader, output, "unsaved")
    old = open_revision(core, conflict_workspace, "hello")
    payload = File.join(directory, "external-payload.rb")
    File.binwrite(payload, "puts 'external'\n")
    response, _, status = Open3.capture3(core, "save", PACKAGE, "hello", CLI,
      conflict_workspace, old, payload, "")
    check(status.success? && response.include?("saved\t"), "external save failed")
    input.write("\x13")
    wait_text(reader, output, "conflict")
    input.write("\e")
    sleep 0.2
    input.write("l")
    wait_text(reader, output, "Discard unsaved draft")
    input.write("y")
    sleep 0.2
    input.write("q")
  end
  check(conflict.include?("conflict"), "revision conflict not visible")

  exercise_workspace = File.join(directory, "exercise-copies")
  exercise = session(tui, core, CLI, exercise_workspace) do |input, output, reader, _pid|
    wait_text(reader, output, "Hello")
    3.times { input.write("\e[B"); sleep 0.1 }
    wait_text(reader, output, "learner")
    input.write("v")
    wait_text(reader, output, "failed", timeout: 45)
    wait_text(reader, output, "Expected")
    input.write("e")
    wait_text(reader, output, "INSERT")
    input.write("\e[H")
    22.times { input.write("\e[3~") }
    input.write('puts "Hello, RustyRuby!"')
    input.write("\x13")
    wait_for(reader, output) do
      File.exist?(File.join(exercise_workspace, "hello_exercise.rb")) &&
        File.binread(File.join(exercise_workspace, "hello_exercise.rb")) == "puts \"Hello, RustyRuby!\"\n".b
    end
    input.write("\e")
    sleep 0.2
    input.write("v")
    wait_text(reader, output, "passed", timeout: 45)
    input.write("q")
  end
  check(exercise.include?("Actual") && exercise.include?("Expected"),
    "exercise feedback missing expected/actual")

  spec_workspace = File.join(directory, "spec-copies")
  native = session(tui, core, CLI, spec_workspace) do |input, output, reader, _pid|
    wait_text(reader, output, "Hello")
    input.write("\e[B")
    wait_text(reader, output, "shouted")
    input.write("\e[B")
    wait_text(reader, output, "specs")
    input.write("r")
    wait_text(reader, output, "passed", timeout: 45)
    input.write("q")
  end
  check(native.include?("specs") && !native.include?("Verify exercise"),
    "spec action label/policy wrong")

  fake = File.join(directory, "looping-rustyrb")
  marker = File.join(directory, "child-pid")
  File.write(fake, "#!/bin/sh\nprintf '%s' \"$$\" > '#{marker}'\nwhile :; do sleep 1; done\n")
  FileUtils.chmod(0o755, fake)
  stop_workspace = File.join(directory, "stop-copies")
  stopped = session(tui, core, fake, stop_workspace, rows: 12, columns: 42) do |input, output, reader, _pid|
    wait_text(reader, output, "Hello")
    input.write("r")
    wait_for(reader, output) { File.exist?(marker) }
    input.write("s")
    wait_text(reader, output, "cancelled", timeout: 20)
    input.write("q")
  end
  child_pid = Integer(File.read(marker))
  begin
    Process.kill(0, child_pid)
    raise "Stop orphaned compiler child #{child_pid}"
  rescue Errno::ESRCH
  end
  check(stopped.include?("cancelled"), "Stop result missing")

  FileUtils.rm_f(marker)
  quit_running = session(tui, core, fake, File.join(directory, "quit-running"),
    rows: 12, columns: 42) do |input, output, reader, _pid|
    wait_text(reader, output, "Hello")
    input.write("r")
    wait_for(reader, output) { File.exist?(marker) }
    input.write("q")
    wait_text(reader, output, "Stopping")
  end
  begin
    Process.kill(0, Integer(File.read(marker)))
    raise "quit orphaned compiler child"
  rescue Errno::ESRCH
  end
  check(quit_running.include?("Stopping"), "quit did not request Stop")

  fake_core = File.join(directory, "old-core")
  File.write(fake_core, "#!/bin/sh\nprintf 'item\\thello\\tHello\\tprogram\\n'\n")
  FileUtils.chmod(0o755, fake_core)
  mismatch = session(tui, fake_core, CLI, File.join(directory, "mismatch")) do |input, output, reader, _pid|
    wait_text(reader, output, "protocol v2")
    input.write("q")
  end
  check(mismatch.include?("protocol v2"), "old protocol not rejected")

  oversized_core = File.join(directory, "oversized-core")
  File.write(oversized_core, <<~SH)
    #!/bin/sh
    case "$1" in
      catalog) printf 'version\\t2\\nitem\\thello\\tHello\\tprogram\\naction\\thello\\trun\\tRun\\n' ;;
      select) printf 'version\\t2\\nselected\\thello\\n' ;;
      open) printf 'version\\t2\\nrevision\\t#{'a' * 64}\\nsource64\\t#{'A' * 87_388}\\n' ;;
    esac
  SH
  FileUtils.chmod(0o755, oversized_core)
  oversized = session(tui, oversized_core, CLI, File.join(directory, "oversized")) do |input, output, reader, _pid|
    wait_text(reader, output, "oversized")
    input.write("q")
  end
  check(oversized.include?("oversized"), "oversized source64 was accepted")

  if (artifacts = ENV["R2R_LEARN_TUI_ARTIFACTS"])
    FileUtils.mkdir_p(artifacts)
    { "edit-save-run" => edited, "dirty-reset" => dirty, "conflict" => conflict,
      "exercise" => exercise, "run-specs" => native, "stop-narrow" => stopped,
      "quit-prompt" => quit_prompt, "quit-running" => quit_running,
      "protocol-mismatch" => mismatch, "oversized" => oversized }.each do |name, trace|
      File.binwrite(File.join(artifacts, "#{name}.pty"), trace)
    end
  end

  puts "Editable learn TUI: PTY edit/save/run, Unicode paste, dirty/reset, conflict, exercise, specs, Stop, narrow, and protocol checks passed."
end
