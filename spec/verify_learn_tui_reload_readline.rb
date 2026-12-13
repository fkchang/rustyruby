require "io/console"
require "open3"
require "pty"
require "rbconfig"
require "tmpdir"
require "timeout"

ROOT = File.expand_path("..", __dir__)
PACKAGE = File.join(ROOT, "packages/rustyruby-learn")
CLI = File.join(ROOT, "bin/rustyrb")
CORE = ENV.fetch("R2R_LEARN_CORE", File.join(ROOT, "target/learning-app/edit-shared/learn-core"))
TUI = ENV.fetch("R2R_LEARN_TUI", File.join(ROOT, "target/learning-app/learn-tui-keys"))

def check(condition, message)
  raise message unless condition
end

def wait_for(reader, trace, timeout: 3)
  Timeout.timeout(timeout) do
    until yield
      trace << reader.read_nonblock(16_384) if IO.select([reader], nil, nil, 0.1)
    end
  end
rescue Timeout::Error
  states = trace.scan(/.{0,30}(?:Reload|unchanged|Original|Saved|Error|passed).{0,100}/m).last(6)
  raise "PTY wait timed out; clears=#{trace.scan("\e[2J").length}; recent states: #{states.inspect}"
end

def session(workspace)
  trace = +"".b
  PTY.spawn({ "TERM" => "xterm-256color", "NO_COLOR" => nil },
    TUI, CORE, PACKAGE, CLI, workspace) do |reader, writer, pid|
    reader.winsize = [26, 90]
    reaped = false
    begin
      yield(writer, reader, trace)
      Timeout.timeout(15) do
        until reaped
          reaped = !Process.waitpid(pid, Process::WNOHANG).nil?
          break if reaped
          if IO.select([reader], nil, nil, 0.1)
            begin
              trace << reader.read_nonblock(16_384)
            rescue EOFError, Errno::EIO
            end
          end
        end
      end
    ensure
      unless reaped
        Process.kill("KILL", pid) rescue Errno::ESRCH
        begin
          Timeout.timeout(2) { Process.wait(pid) }
        rescue Errno::ECHILD, Timeout::Error
          Process.detach(pid) rescue Errno::ECHILD
        end
      end
    end
  end
  check(trace.include?("\e[?1049l"), "terminal was not restored")
  trace
end

def open_revision(workspace)
  output, error, status = Open3.capture3(CORE, "open", PACKAGE, "hello", CLI,
    workspace, "", "", "")
  check(status.success?, "core open failed: #{output} #{error}")
  output[/^revision\t([0-9a-f]{64})$/, 1]
end

def save_external(workspace, text, payload)
  revision = open_revision(workspace)
  File.binwrite(payload, text)
  output, error, status = Open3.capture3(CORE, "save", PACKAGE, "hello", CLI,
    workspace, revision, payload, "")
  check(status.success? && output.include?("saved\t"), "external save failed: #{output} #{error}")
end

check(File.executable?(CORE) && File.executable?(TUI), "build v2 core and TUI before focused PTY test")

Dir.mktmpdir("learn-tui-readline-") do |directory|
  fixture = File.binread(File.join(PACKAGE, "examples/hello.rb"))
  workspace = File.join(directory, "reload")
  copy = File.join(workspace, "hello.rb")
  reload_trace = session(workspace) do |input, reader, trace|
    wait_for(reader, trace) { trace.include?("Hello") }
    input.write("e")
    wait_for(reader, trace) { trace.include?("INSERT") }
    input.write("\e[200~# edited\n\e[201~")
    wait_for(reader, trace) { trace.include?("unsaved") }
    clear_before = trace.scan("\e[2J").length
    input.write("\x0c") # Ctrl-L repaints without saving the draft.
    wait_for(reader, trace) { trace.scan("\e[2J").length > clear_before }
    clear_at = trace.rindex("\e[2J")
    wait_for(reader, trace, timeout: 3) { trace[clear_at..].include?("\e[?25l") }
    frame_before = trace.scan("\e[?25l").length
    input.write("\e")
    wait_for(reader, trace) { trace.scan("\e[?25l").length > frame_before }
    input.write("r")
    wait_for(reader, trace, timeout: 45) { trace.include?("passed") }
    sleep 0.25
    check(File.binread(copy).start_with?("# edited\n"), "Run did not autosave edit")

    input.write("l")
    wait_for(reader, trace) { trace.include?("unchanged") }
    check(!trace.include?("Discard"), "clean Reload opened a discard prompt")
    save_external(workspace, "puts 'external'\n", File.join(directory, "external.rb"))
    input.write("l")
    wait_for(reader, trace) { trace.include?("external") }
    clear_before = trace.scan("\e[2J").length
    input.write("\x0c")
    wait_for(reader, trace) { trace.scan("\e[2J").length > clear_before }
    wait_for(reader, trace, timeout: 3) { trace[trace.rindex("\e[2J")..].include?("\e[?25l") }
    check(trace[trace.rindex("\e[2J")..].include?("disk"),
      "Reload did not report new saved content")
    check(trace.include?("external"), "Reload did not show external saved edit")

    before_prompt = trace.length
    input.write("x")
    wait_for(reader, trace) { trace[before_prompt..].include?("shipped") }
    clear_before = trace.scan("\e[2J").length
    input.write("\x0c")
    wait_for(reader, trace) { trace.scan("\e[2J").length > clear_before }
    wait_for(reader, trace, timeout: 3) { trace[trace.rindex("\e[2J")..].include?("\e[?25l") }
    check(trace[trace.rindex("\e[2J")..].include?("Replace") &&
      trace[trace.rindex("\e[2J")..].include?("original"),
      "Ctrl-L lost Restore confirmation")
    input.write("N")
    sleep 0.2
    check(File.binread(copy) == "puts 'external'\n", "uppercase N reset the saved copy")
    input.write("xY")
    wait_for(reader, trace) { File.binread(copy) == fixture }
    clear_before = trace.scan("\e[2J").length
    input.write("\x0c")
    wait_for(reader, trace) { trace.scan("\e[2J").length > clear_before }
    wait_for(reader, trace) { trace[trace.rindex("\e[2J")..].include?("\e[?25l") }
    check(trace[trace.rindex("\e[2J")..].include?("Restored") &&
      trace[trace.rindex("\e[2J")..].include?("original"),
      "Restore status did not explain the replacement")

    input.write("e")
    sleep 0.2
    unsaved_before = trace.scan("unsaved").length
    input.write("#")
    wait_for(reader, trace) { trace.scan("unsaved").length > unsaved_before }
    frame_before = trace.scan("\e[?25l").length
    input.write("\e")
    wait_for(reader, trace) { trace.scan("\e[?25l").length > frame_before }
    before_reload_prompt = trace.length
    input.write("l")
    wait_for(reader, trace) { trace[before_reload_prompt..].include?("Y/N") }
    input.write("N")
    sleep 0.2
    input.write("lY")
    wait_for(reader, trace) { trace.include?("discarded") }
    input.write("q")
  end
  check(File.binread(copy) == fixture, "Reload/Restore changed shipped fixture or saved copy")

  movement_workspace = File.join(directory, "movement")
  save_external(movement_workspace, "alpha beta\ncafé two\n", File.join(directory, "movement.rb"))
  movement_copy = File.join(movement_workspace, "hello.rb")
  movement_trace = session(movement_workspace) do |input, reader, trace|
    wait_for(reader, trace) { trace.include?("alpha") }
    input.write("e")
    wait_for(reader, trace) { trace.include?("INSERT") }
    input.write("\x05!\x01>\x06X\x02Y\x0eZ\x10Q\x13")
    wait_for(reader, trace) { File.binread(movement_copy) == ">aYXQlpha beta!\ncafZé two\n".b }
    input.write("\e")
    sleep 0.2
    input.write("q")
  end

  kill_workspace = File.join(directory, "kill")
  save_external(kill_workspace, "café alpha\n", File.join(directory, "kill.rb"))
  kill_copy = File.join(kill_workspace, "hello.rb")
  kill_trace = session(kill_workspace) do |input, reader, trace|
    wait_for(reader, trace) { trace.include?("café".b) }
    input.write("e")
    wait_for(reader, trace) { trace.include?("INSERT") }
    input.write("\x05\x17\x19\x01\x06\x06\x06\x06\x0b\x19\x15\x19\x01\x04\x13")
    wait_for(reader, trace) { File.binread(kill_copy) == "afé alpha\n".b }
    input.write("\e")
    sleep 0.2
    input.write("q")
  end

  check(reload_trace.include?("unchanged") && reload_trace.include?("from disk"),
    "Reload statuses did not distinguish saved state")
  check(movement_trace.include?("INSERT") && kill_trace.include?("INSERT"),
    "editor focus was lost during Readline keys")
  check(File.binread(File.join(PACKAGE, "examples/hello.rb")) == fixture,
    "focused test modified shipped fixture")
  if (artifact = ENV["R2R_LEARN_TUI_FOCUSED_TRACE"])
    File.binwrite(artifact, reload_trace + movement_trace + kill_trace)
  end
end

puts "Learn TUI focused PTY: Run autosave, Reload/Restore, uppercase confirmation, and Readline Unicode keys passed."
