require "io/console"
require "pty"
require "tmpdir"
require "timeout"

binary = ENV.fetch("R2R_UNIVERSITY_TUI")
core = ENV.fetch("R2R_UNIVERSITY_CORE")
root = ENV.fetch("R2R_UNIVERSITY_ROOT")
compiler = ENV.fetch("R2R_UNIVERSITY_COMPILER")

def wait_for(reader, trace, timeout: 6)
  Timeout.timeout(timeout) do
    until yield
      trace << reader.read_nonblock(16_384) if IO.select([reader], nil, nil, 0.1)
    end
  end
rescue Timeout::Error
  raise "University PTY wait timed out: #{trace[-280, 280].inspect}"
end

def session(binary, core, root, compiler, workspace, rows:, columns:)
  trace = +"".b
  PTY.spawn({ "TERM" => "xterm-256color", "NO_COLOR" => nil }, binary, core,
    root, compiler, workspace, "university") do |reader, writer, pid|
    reader.winsize = [rows, columns]
    reaped = false
    begin
      yield(writer, reader, trace)
      Timeout.timeout(10) do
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
  raise "terminal not restored" unless trace.include?("\e[?1049l")
  trace
end

Dir.mktmpdir("rustyruby-university-tui-") do |workspace|
  first = session(binary, core, root, compiler, workspace, rows: 24, columns: 80) do |input, reader, trace|
    wait_for(reader, trace) { trace.include?("University") && trace.include?("Name") }
    raise "fresh course progress missing" unless trace.include?("0/5")
    wait_for(reader, trace) do
      trace.include?("Why:") && trace.include?("Task:") && trace.include?("Expected:")
    end
    input.write("h")
    wait_for(reader, trace) { trace.include?("Hint:") }
    clear_before = trace.scan("\e[2J").length
    input.write("h\x0c")
    wait_for(reader, trace) { trace.scan("\e[2J").length > clear_before }
    wait_for(reader, trace) { trace[trace.rindex("\e[2J")..].include?("\e[?25l") }
    raise "hint did not hide" if trace[trace.rindex("\e[2J")..].include?("Hint:")

    input.write("v")
    wait_for(reader, trace, timeout: 60) { trace.include?("differs") }
    raise "mismatch feedback missing" unless trace.include?("Expected:") && trace.include?("Actual:")

    input.write("e")
    wait_for(reader, trace) { trace.include?("INSERT") }
    input.write("\x0e\x05\e[D\x7f\x7f\x7f\x7fMira\x13")
    copy = File.join(workspace, "uni_hello.rb")
    wait_for(reader, trace) { File.binread(copy).include?('agent = "Mira"') }
    input.write("\e")
    sleep 0.2
    completed_before = trace.scan("✓".b).length
    input.write("v")
    wait_for(reader, trace, timeout: 60) { trace.scan("✓".b).length > completed_before }

    input.write("e")
    sleep 0.2
    before_unsaved = trace.scan("unsaved").length
    input.write("#")
    wait_for(reader, trace) { trace.scan("unsaved").length > before_unsaved }
    input.write("\e")
    sleep 0.2
    input.write("n")
    wait_for(reader, trace) { trace.include?("Unsaved") }
    input.write("c")
    sleep 0.2
    input.write("n")
    sleep 0.2
    input.write("d")
    wait_for(reader, trace) { trace.include?("weights") }
    input.write("q")
  end
  raise "completed step lost after dirty discard" unless File.binread(File.join(workspace, "uni_hello.rb")).include?('agent = "Mira"')

  resumed = session(binary, core, root, compiler, workspace, rows: 12, columns: 42) do |input, reader, trace|
    wait_for(reader, trace) { trace.include?("University") && trace.include?("weights") }
    raise "resume did not choose second step" unless trace.include?("2/5")
    input.write("h")
    5.times { input.write("\e[6~") }
    wait_for(reader, trace) { trace.include?("Hint:") }
    input.write("q")
  end

  raise "course title missing from PTY" unless first.include?("University") && resumed.include?("University")
  File.binwrite(ENV["R2R_UNIVERSITY_TRACE"], first + resumed) if ENV["R2R_UNIVERSITY_TRACE"]
end

puts "University TUI PTY: hint, mismatch, keyboard edit/pass, dirty Continue, and narrow resume passed."
