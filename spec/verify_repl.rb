require "fileutils"
require "open3"
require "rbconfig"
require "tmpdir"
require "pty"
require "timeout"
require_relative "../lib/rustyruby/commands"
require_relative "../lib/rustyruby/repl_compiler"

module ReplChecks
  CLI = [RbConfig.ruby, File.expand_path("../bin/rustyrb", __dir__)]

  def self.verify
    Dir.mktmpdir("rustyruby-repl-check-") do |directory|
      compiler = RustyRuby::ReplCompiler.new(File.join(directory, "session.rb"))
      cell = compiler.prepare("score = 12\nputs \"ONCE\"\n")
      compiler.commit(cell)
      next_cell = compiler.prepare("score += 3\n")
      raise "earlier effect replayed" if next_cell.rust.include?("ONCE") || next_cell.rust.include?("12_i64")
      compiler.commit(next_cell)
      begin
        compiler.prepare("score += true\n")
        raise "invalid input accepted"
      rescue RustyRuby::Unsupported
        # Rejected input must not contaminate the next candidate.
      end
      begin
        compiler.prepare("score = \"wrong type\"\n")
        raise "type-changing assignment accepted"
      rescue RustyRuby::Unsupported
      end
      raise "local state lost" unless compiler.prepare("puts score\n").rust.include?("v_score")
      raise "multiline def not recognized" unless compiler.incomplete?("def double(value)\n")
      cell = compiler.prepare("def double(value)\n value * 2\nend\n")
      raise "unused helper compiled without argument types" if cell.rust.include?("fn rule_double")
      compiler.commit(cell)
      raise "helper not emitted" unless compiler.prepare("puts double(score)\n").rust.include?("fn rule_double")
      begin
        compiler.prepare("require 'json'\n")
        raise "imports accepted by REPL prototype"
      rescue RustyRuby::Unsupported
      end
    end
    puts "Incremental compiler: emits only new work, retains locals/helpers, and rejects unsupported/type-changing inputs."

    engine = ENV.fetch("RUSTYRUBY_EVCXR") { abort "Set RUSTYRUBY_EVCXR to evcxr 0.23.x for the live REPL check." }
    input = <<~'RUBY'
      score = 12
      puts "SIDE_EFFECT_ONCE"
      score += 3
      puts score
      def double(value)
        value * 2
      end
      puts double(score)
      score += true
      puts score
      word = "héllo"
      puts word
      puts word.length
      puts ">> this is user output"
      require "json"
      puts score
      puts 9223372036854775807 + 1
      puts score
      score = 7
      puts score
      \reset
      puts score
      score = 4
      puts score
      \quit
    RUBY
    out, err, status = Open3.capture3(*CLI, "repl", "--evcxr", engine, stdin_data: input)
    expected = "SIDE_EFFECT_ONCE\n15\n30\n15\nhéllo\n5\n>> this is user output\n15\n7\nSession reset; previous statements will not be replayed.\n4\n"
    printed = out.lines.reject { |line| line.start_with?("=> ") }.join
    raise "unexpected REPL output: #{out.inspect}\n#{err}" unless status.success? && printed.b == expected.b
    %w[incompatible require Runtime].each { |text| raise "missing diagnostic #{text}: #{err}" unless err.include?(text) }
    raise "native failure did not reset" unless err.include?("Session reset; prior effects are not undone or replayed.")
    raise "stale variable was retained after reset" unless err.scan("unsupported call score").length == 2

    out, err, status = Open3.capture3(*CLI, "repl", "--evcxr", engine, stdin_data: "puts 'before EOF'\ndef unfinished(value)\n")
    raise "incomplete EOF executed" unless status.success? && out == "before EOF\n=> nil\n" && err.include?("Incomplete Ruby input discarded")
    puts "Live Evcxr: persistent scalars/helper, Unicode, prompt-like output, exactly-once effect, rejection recovery, panic reset, explicit reset, and incomplete EOF passed."
    interactive(engine)
  end

  def self.read_until(reader, text, writer = nil)
    output = +""
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 60
    until output.include?(text)
      remaining = deadline - Process.clock_gettime(Process::CLOCK_MONOTONIC)
      raise "terminal did not reach #{text.inspect}: #{output.inspect}" unless remaining.positive? && IO.select([reader], nil, nil, remaining)
      chunk = reader.readpartial(4096)
      writer&.write("\e[1;1R") if chunk.include?("\e[6n")
      output << chunk
    end
    output
  end

  def self.interactive(engine)
    Dir.mktmpdir("rustyruby-history-") do |directory|
      legacy_history = File.join(directory, "ruby2rust", "repl-history.jsonl")
      FileUtils.mkdir_p(File.dirname(legacy_history))
      legacy_contents = JSON.generate("6 * 7") + "\n"
      File.write(legacy_history, legacy_contents)
      terminal_session(engine, directory) do |reader, writer|
        read_until(reader, "rustyrb> ", writer)
        writer.write("\C-p\n")
        read_until(reader, "=> 42", writer)
        writer.write("score = 9\C-a\C-k")
        writer.puts "score = 2"
        read_until(reader, "=> 2", writer)
        writer.puts "def triple(value)"
        read_until(reader, " ... ", writer)
        writer.puts "value * 3"
        writer.puts "end"
        read_until(reader, "=> :triple", writer)
        writer.write("tri\t(sco\t)\n")
        read_until(reader, "=> 6", writer)
        writer.puts "class Widget"
        writer.puts "end"
        read_until(reader, "=> nil", writer)
        writer.write("Wid\t.new\n")
        read_until(reader, "=> #<Widget>", writer)
        writer.write("pu\t 17\n")
        output = read_until(reader, "=> nil", writer)
        raise "global completion failed: #{output.inspect}" unless output.gsub(/\e\[[0-?]*[ -\/]*[@-~]/, "").include?("\r\n17\r\n")
        writer.puts "class Counter"
        writer.puts "attr_reader :value"
        writer.puts "def initialize(value)"
        writer.puts "@value = value"
        writer.puts "end"
        writer.puts "def bump(amount)"
        writer.puts "@value + amount"
        writer.puts "end"
        writer.puts "end"
        read_until(reader, "=> :bump", writer)
        writer.write("counter = Counter.ne\t(12)\n")
        read_until(reader, "=> #<Counter @value=12>", writer)
        writer.write("counter.bu\t(3)\n")
        read_until(reader, "=> 15", writer)
        writer.write("counter.val\t\n")
        read_until(reader, "=> 12", writer)
        writer.puts 'names = {alice: "Alice"}'
        read_until(reader, '=> {:alice => "Alice"}', writer)
        writer.write("names.fe\t(:alice)\n")
        read_until(reader, '=> "Alice"', writer)
        writer.write("_.len\t\n")
        read_until(reader, "=> 5", writer)
        writer.write("\\res\t\n")
        read_until(reader, "Session reset; previous statements will not be replayed.", writer)
        writer.write("sco\t\n")
        read_until(reader, "unsupported call sco;", writer)
        writer.puts "40 + 2"
        read_until(reader, "=> 42", writer)
      end
      history = File.join(directory, "rustyruby", "repl-history.jsonl")
      raise "history not saved" unless File.read(history).include?("40 + 2")
      raise "legacy history lost" unless File.read(history).include?("6 * 7")
      raise "legacy history modified" unless File.read(legacy_history) == legacy_contents
      File.write(legacy_history, JSON.generate("8 * 8") + "\n")
      terminal_session(engine, directory) do |reader, writer|
        read_until(reader, "rustyrb> ", writer)
        writer.write("\C-p\n")
        read_until(reader, "=> 42", writer)
      end
    end
    puts "Interactive PTY: name/receiver/reader/constructor/_/command completion, reset, multiline input, Emacs editing, persistent history, and clean exit passed."
  end

  def self.terminal_session(engine, directory)
    PTY.spawn({"XDG_STATE_HOME" => directory, "TERM" => "xterm"}, *CLI, "repl", "--evcxr", engine) do |reader, writer, pid|
      writer.sync = true
      yield reader, writer
      writer.puts "\\quit"
      status = Timeout.timeout(15) do
        begin
          loop { reader.readpartial(4096) }
        rescue EOFError, Errno::EIO
        end
        Process.wait2(pid).last
      end
      raise "interactive REPL failed" unless status.success?
    end
  end
end

ReplChecks.verify if $PROGRAM_NAME == __FILE__
