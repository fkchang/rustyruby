require "io/console"
require "pty"
require "tmpdir"
require "timeout"

repo = File.expand_path("..", __dir__)
binary = ENV.fetch("R2R_LEARN_TUI")
core = ENV.fetch("R2R_LEARN_CORE")
package = ENV.fetch("R2R_LEARN_ROOT")
compiler = ENV.fetch("R2R_LEARN_COMPILER", File.join(repo, "bin/rustyrb"))

def wait_for(reader, trace, timeout: 5)
  Timeout.timeout(timeout) do
    until yield
      trace << reader.read_nonblock(16_384) if IO.select([reader], nil, nil, 0.1)
    end
  end
rescue Timeout::Error
  raise "catalog PTY wait timed out: #{trace[-300, 300].inspect}"
end

Dir.mktmpdir("learn-catalog-pty-") do |workspace|
  original = File.binread(File.join(package, "examples/interop.rb"))
  trace = +"".b
  PTY.spawn({ "TERM" => "xterm-256color", "NO_COLOR" => nil }, binary, core,
    package, compiler, workspace) do |reader, writer, pid|
    reader.winsize = [12, 42]
    reaped = false
    begin
      wait_for(reader, trace) { trace.include?("1/10") }
      writer.write("]")
      wait_for(reader, trace) { trace.include?("5/10") }
      writer.write("]")
      wait_for(reader, trace) { trace.include?("9/10") }
      writer.write("\e[B")
      wait_for(reader, trace) { trace.include?("10/10") }
      clears = trace.scan("\e[2J").length
      writer.write("\x0c")
      wait_for(reader, trace) { trace.scan("\e[2J").length > clears }
      wait_for(reader, trace) { trace[trace.rindex("\e[2J")..].include?("\e[?25l") }
      redraw = trace[trace.rindex("\e[2J")..]
      raise "late selection clipped" unless redraw.include?("Format") &&
        redraw.include?("itoa") && redraw.include?("10/10")
      raise "current category missing" unless redraw.include?("Rust") && redraw.include?("interop")

      writer.write("e")
      wait_for(reader, trace) { trace.include?("INSERT") }
      writer.write("#")
      wait_for(reader, trace) { trace.include?("unsaved") }
      writer.write("\e")
      sleep 0.2
      writer.write("[")
      wait_for(reader, trace) { trace.include?("Unsaved") }
      writer.write("c")
      clears = trace.scan("\e[2J").length
      writer.write("\x0c")
      wait_for(reader, trace) { trace.scan("\e[2J").length > clears }
      wait_for(reader, trace) { trace[trace.rindex("\e[2J")..].include?("\e[?25l") }
      after_cancel = trace[trace.rindex("\e[2J")..]
      raise "dirty cancel changed selection" unless after_cancel.include?("10/10") &&
        after_cancel.include?("unsaved")
      writer.write("q")
      wait_for(reader, trace) { trace.include?("Discard") }
      writer.write("d")
      Timeout.timeout(8) do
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
        Process.wait(pid) rescue Errno::ECHILD
      end
    end
  end
  raise "terminal was not restored" unless trace.include?("\e[?1049l")
  raise "dirty navigation wrote learner copy" unless
    File.binread(File.join(workspace, "interop.rb")) == original
  File.binwrite(ENV["R2R_LEARN_CATALOG_TRACE"], trace) if ENV["R2R_LEARN_CATALOG_TRACE"]
end

puts "Catalog TUI PTY: category jumps, late visible selection, position, and dirty cancel passed."
