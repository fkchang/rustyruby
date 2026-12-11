require "open3"
require "tmpdir"
require "rbconfig"
require "pty"
require "timeout"
require_relative "../lib/rustyruby/commands"
require_relative "../lib/rustyruby/repl_compiler"
require_relative "verify_repl"

cli = [RbConfig.ruby, File.expand_path("../bin/rustyrb", __dir__)]
Dir.mktmpdir("rustyrb-inspection-") do |directory|
  path = File.join(directory, "main.rb")
  missing = File.join(directory, "missing.txt")
  text_a, text_b = "a" * 45, "b" * 45
  source = <<~SOURCE
    a = [1, 2]
    alias_a = p(a)
    alias_a << 3
    puts a.length
    alias_b = pp(a)
    alias_b << 4
    puts a.length
    number = p(7)
    puts number + 1
    p "hello"
    p :hello
    p nil
    p()
    pp()
    def observed
      puts "ONCE"
      7
    end
    puts pp(observed)
    tree = {alice: {first: #{text_a.inspect}, last: #{text_b.inspect}}}
    pp tree
    native = File.read_result(#{missing.inspect})
    p native
    pp native
    puts native.err?
    native_alias = p(native)
    puts native_alias.err?
  SOURCE
  File.write(path, source)
  binary = File.join(directory, "inspection")
  out, err, status = Open3.capture3(*cli, "build", path, "--out", binary)
  raise "inspection build failed: #{out}\n#{err}" unless status.success?
  out, err, status = Open3.capture3({"COLUMNS" => "20", "RUSTYRUBY_REPL_COLOR" => "1"}, binary)
  expected_start = "[1, 2]\n3\n[1, 2, 3]\n4\n7\n8\n\"hello\"\n:hello\nnil\nONCE\n7\n7\n"
  expected_tree = <<~OUTPUT
    {
      :alice => {
        :first => #{text_a.inspect},
        :last => #{text_b.inspect}
      }
    }
  OUTPUT
  raise "inspection execution failed: #{out}\n#{err}" unless status.success? && err.empty? && out.start_with?(expected_start) && out.include?(expected_tree)
  raise "p/pp consumed native Result: #{out}" unless out.end_with?("true\n") && out.scan("Err(IOError(").length == 3
  raise "piped output colored" if out.include?("\e[")

  [{"NO_COLOR" => nil}, {"NO_COLOR" => "1"}].each do |color_env|
    output = +""
    PTY.spawn({"TERM" => "xterm", "COLUMNS" => "40", **color_env}, binary) do |reader, _writer, pid|
      Timeout.timeout(20) do
        begin
          loop { output << reader.readpartial(4096) }
        rescue EOFError, Errno::EIO
        end
        raise "terminal printer failed" unless Process.wait2(pid).last.success?
      end
    end
    if color_env["NO_COLOR"]
      raise "NO_COLOR ignored" if output.include?("\e[")
    else
      raise "terminal pretty-print colors absent" unless output.include?("\e[36m") && output.include?("\e[32m")
    end
  end
  compiler = RustyRuby::ReplCompiler.new(File.join(directory, "session.rb"))
  %w[p pp].each do |method|
    begin
      compiler.prepare("#{method}(1, 2)")
      raise "multiple inspection arguments accepted"
    rescue RustyRuby::Unsupported => error
      raise error.message unless error.message.include?("zero or one value")
    end
  end
  compiler.commit(compiler.prepare('r = Result.of(Integer, String).err("failed")'))
  compiler.commit(compiler.prepare('moved = pp(r)'))
  begin
    compiler.prepare('r.err?')
    raise "inspection return failed to transfer Result ownership"
  rescue RustyRuby::Unsupported => error
    raise error.message unless error.message.include?("has been moved")
  end
  puts "Inspection: return values, direct array aliases, nested layout, non-Clone Result borrowing, deterministic pipes, terminal colors, and NO_COLOR passed."

  if (engine = ENV["RUSTYRUBY_EVCXR"])
    input = <<~'SOURCE'
      a = [1, 2]
      p a
      _ << 3
      a
      b = pp(a)
      b << 4
      a
      r = Result.of(Integer, String).err("not ready")
      p r
      pp r
      _.err?
      r.err?
      p()
      pp()
      \quit
    SOURCE
    expected = <<~'OUTPUT'
      => [1, 2]
      [1, 2]
      => [1, 2]
      => [1, 2, 3]
      => [1, 2, 3]
      [1, 2, 3]
      => [1, 2, 3]
      => [1, 2, 3, 4]
      => [1, 2, 3, 4]
      => Err("not ready")
      Err("not ready")
      => Err("not ready")
      Err("not ready")
      => Err("not ready")
      => true
      => true
      => nil
      => nil
    OUTPUT
    out, err, status = Open3.capture3(*cli, "repl", "--evcxr", engine, stdin_data: input)
    raise "live inspection failed:\n#{out}\n#{err}" unless status.success? && out == expected && !err.match?(/Runtime error:|Native evaluation failed/)
    puts "Live REPL: p/pp results echo normally, _ and arrays preserve aliases, and Results remain usable."
    previous_color = ENV["NO_COLOR"]
    begin
      [nil, "1"].each do |no_color|
        no_color ? ENV["NO_COLOR"] = no_color : ENV.delete("NO_COLOR")
        ReplChecks.terminal_session(engine, directory) do |reader, writer|
          ReplChecks.read_until(reader, "rustyrb> ", writer)
          writer.puts 'pp({answer: "forty two"})'
          output = ReplChecks.read_until(reader, '=> {:answer => "forty two"}', writer)
          colored = output.include?("\e[36m:answer\e[0m") && output.include?("\e[32m\"forty two\"\e[0m")
          raise "REPL pretty color mismatch: #{output.inspect}" unless colored == no_color.nil?
        end
      end
    ensure
      previous_color ? ENV["NO_COLOR"] = previous_color : ENV.delete("NO_COLOR")
    end
    puts "Live terminal REPL: pretty-print color survives Evcxr transport and honors NO_COLOR."

  end
end
