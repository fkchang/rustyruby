require "fileutils"
require "open3"
require "rbconfig"
require "tmpdir"
require "pty"
require_relative "../lib/ruby2rust/commands"
require_relative "../lib/ruby2rust/repl_compiler"

module ReplChecks
  CLI = [RbConfig.ruby, File.expand_path("../bin/ruby2rust", __dir__)]

  def self.verify
    Dir.mktmpdir("ruby2rust-repl-check-") do |directory|
      compiler = Ruby2Rust::ReplCompiler.new(File.join(directory, "session.rb"))
      cell = compiler.prepare("score = 12\nputs \"ONCE\"\n")
      compiler.commit(cell)
      next_cell = compiler.prepare("score += 3\n")
      raise "earlier effect replayed" if next_cell.rust.include?("ONCE") || next_cell.rust.include?("12_i64")
      compiler.commit(next_cell)
      begin
        compiler.prepare("score += true\n")
        raise "invalid input accepted"
      rescue Ruby2Rust::Unsupported
        # Rejected input must not contaminate the next candidate.
      end
      begin
        compiler.prepare("score = \"wrong type\"\n")
        raise "type-changing assignment accepted"
      rescue Ruby2Rust::Unsupported
      end
      raise "local state lost" unless compiler.prepare("puts score\n").rust.include?("v_score")
      raise "multiline def not recognized" unless compiler.incomplete?("def double(value)\n")
      cell = compiler.prepare("def double(value)\n value * 2\nend\n")
      raise "unused helper executed code" unless cell.rust.empty?
      compiler.commit(cell)
      raise "helper not emitted" unless compiler.prepare("puts double(score)\n").rust.include?("fn rule_double")
      begin
        compiler.prepare("values = [1, 2]\n")
        raise "arrays accepted by scalar prototype"
      rescue Ruby2Rust::Unsupported
      end
    end
    puts "Incremental compiler: emits only new work, retains locals/helpers, and rejects unsupported/type-changing inputs."

    engine = ENV.fetch("RUBY2RUST_EVCXR") { abort "Set RUBY2RUST_EVCXR to evcxr 0.23.x for the live REPL check." }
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
      values = [1, 2]
      puts score
      puts 9223372036854775807 + 1
      puts score
      score = 7
      puts score
      :reset
      puts score
      score = 4
      puts score
      :quit
    RUBY
    out, err, status = Open3.capture3(*CLI, "repl", "--evcxr", engine, stdin_data: input)
    expected = "SIDE_EFFECT_ONCE\n15\n30\n15\nhéllo\n5\n>> this is user output\n15\n7\nSession reset; previous statements will not be replayed.\n4\n"
    raise "unexpected REPL output: #{out.inspect}\n#{err}" unless status.success? && out.b == expected.b
    %w[incompatible array_node panicked].each { |text| raise "missing diagnostic #{text}: #{err}" unless err.include?(text) }
    raise "native failure did not reset" unless err.include?("Session reset; prior effects are not undone or replayed.")
    raise "stale variable was retained after reset" unless err.scan("unsupported call score").length == 2

    out, err, status = Open3.capture3(*CLI, "repl", "--evcxr", engine, stdin_data: "puts 'before EOF'\ndef unfinished(value)\n")
    raise "incomplete EOF executed" unless status.success? && out == "before EOF\n" && err.include?("Incomplete Ruby input discarded")
    puts "Live Evcxr: persistent scalars/helper, Unicode, prompt-like output, exactly-once effect, rejection recovery, panic reset, explicit reset, and incomplete EOF passed."
    interactive(engine)
  end

  def self.read_until(reader, text)
    output = +""
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 60
    until output.include?(text)
      remaining = deadline - Process.clock_gettime(Process::CLOCK_MONOTONIC)
      raise "terminal did not reach #{text.inspect}: #{output.inspect}" unless remaining.positive? && IO.select([reader], nil, nil, remaining)
      output << reader.readpartial(4096)
    end
    output
  end

  def self.interactive(engine)
    PTY.spawn(*CLI, "repl", "--evcxr", engine) do |reader, writer, pid|
      read_until(reader, "r2r> ")
      writer.puts "score = 2"
      read_until(reader, "r2r> ")
      writer.puts "def triple(value)"
      read_until(reader, " ... ")
      writer.puts "value * 3"
      read_until(reader, " ... ")
      writer.puts "end"
      read_until(reader, "r2r> ")
      writer.puts "puts triple(score)"
      output = read_until(reader, "r2r> ")
      raise "interactive helper did not return 6: #{output.inspect}" unless output.include?("\r\n6\r\n")
      writer.puts ":quit"
      _, status = Process.wait2(pid)
      raise "interactive REPL failed" unless status.success?
    end
    puts "Interactive PTY: prompt, multiline helper definition, persistent variable, and clean exit passed."
  end
end

ReplChecks.verify
