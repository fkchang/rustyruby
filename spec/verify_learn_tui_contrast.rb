require "io/console"
require "open3"
require "pty"
require "rbconfig"
require "tmpdir"
require "timeout"

root = File.expand_path("..", __dir__)
core = ENV.fetch("R2R_LEARN_CORE", File.join(root, "target/learning-app/edit-shared/learn-core"))
raise "build the shared v2 core first" unless File.executable?(core)

Dir.mktmpdir("learn-tui-contrast-") do |directory|
  binary = ENV.fetch("R2R_LEARN_TUI", File.join(directory, "learn-tui"))
  unless ENV.key?("R2R_LEARN_TUI")
    source = File.join(root, "packages/rustyruby-learn/ui/tui/main.rb")
    binding = File.join(root, "packages/rustyruby-learn/rustyruby/bindings/learn_tui.rb")
    cli = File.join(root, "bin/rustyrb")
    output, error, status = Open3.capture3(RbConfig.ruby, cli, "build", "--force",
      "--plugin", binding, source, "--out", binary)
    raise "TUI build failed: #{output}#{error}" unless status.success?
  end

  trace = +"".b
  workspace = File.join(directory, "copies")
  PTY.spawn({ "TERM" => "xterm-256color", "COLORFGBG" => "0;15", "NO_COLOR" => nil },
    binary, core, File.join(root, "packages/rustyruby-learn"),
    File.join(root, "bin/rustyrb"), workspace) do |reader, writer, pid|
    reader.winsize = [26, 90]
    begin
      Timeout.timeout(8) do
        until trace.include?("puts")
          trace << reader.read_nonblock(16_384) if IO.select([reader], nil, nil, 0.1)
        end
      end
      browse = trace.dup
      source_style = /\e\[[0-9;]*48;2;40;40;40mputs/.match?(browse)
      raise "unfocused first Ruby token lacks syntax foreground on dark background" unless source_style
      raise "code pane has no explicit dark background" unless browse.include?("48;2;40;40;40")
      raise "unfocused cursor painted a light block" if browse.include?("48;2;255;255;255")
      title_at = browse.index("RustyRuby")
      title_start = browse.rindex("\e[1;1H", title_at)
      raise "header did not use terminal default foreground" unless title_start &&
        !browse[title_start...title_at].include?("38;")

      writer.write("e")
      Timeout.timeout(8) do
        until trace.include?("48;2;235;219;178")
          trace << reader.read_nonblock(16_384) if IO.select([reader], nil, nil, 0.1)
        end
      end
      writer.write("\e")
      sleep 0.2
      writer.write("q")
      Timeout.timeout(8) do
        until Process.waitpid(pid, Process::WNOHANG)
          if IO.select([reader], nil, nil, 0.1)
            begin
              trace << reader.read_nonblock(16_384)
            rescue EOFError, Errno::EIO
            end
          end
        end
      end
      raise "terminal not restored" unless trace.include?("\e[?1049l")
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
end

puts "Learn TUI contrast: default chrome text, dark syntax cells, readable first token, focused cursor, and restore passed."
