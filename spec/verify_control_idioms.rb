require "open3"
require "rbconfig"
require "tmpdir"
require_relative "../lib/rustyruby/commands"
require_relative "../lib/rustyruby/repl_compiler"

module ControlIdiomVerification
  ROOT = File.expand_path("..", __dir__)
  CLI = [RbConfig.ruby, File.join(ROOT, "bin/rustyrb")].freeze

  module_function

  def capture_bounded(*command)
    Open3.popen3(*command, pgroup: true) do |input, output, error, process|
      input.close
      stdout = Thread.new { output.read }
      stderr = Thread.new { error.read }
      unless process.join(25)
        Process.kill("KILL", -process.pid)
        raise "timed out: #{command.join(' ')}"
      end
      [stdout.value, stderr.value, process.value]
    end
  end

  def native_parity(path, source)
    File.write(path, source)
    ruby_out, ruby_err, ruby_status = capture_bounded(RbConfig.ruby, path)
    native_out, native_err, native_status = capture_bounded(*CLI, "run", path)
    raise "CRuby fixture failed: #{ruby_err}" unless ruby_status.success?
    raise "native control flow failed: #{native_err}" unless native_status.success?
    raise "control flow output differs: #{ruby_out.inspect} != #{native_out.inspect}" unless ruby_out == native_out
  end

  def rejects(path, source, message)
    File.write(path, source)
    _, error, status = capture_bounded(*CLI, "run", path)
    raise "accepted unsupported control flow: #{source}" if status.success?
    raise "wrong diagnostic: #{error}" unless error.include?(message) && error.include?("#{path}:")
  end

  def run
    Dir.mktmpdir("rustyruby-control-") do |directory|
      path = File.join(directory, "control.rb")
      native_parity(path, <<~'RUBY')
        def observed(value)
          puts "subject"
          value
        end
        number = 2
        label = case observed(number)
        when 0, 1 then "early"
        when 2..3 then "middle"
        else "late"
        end
        puts label
        case 4
        when 1...4 then puts "wrong"
        when 4, 5 then puts "four"
        else puts "wrong"
        end
        case "blue"
        when "red", "blue" then puts "color"
        end
        count = 0
        result = loop do
          count += 1
          break "done" if count == 3
        end
        puts result
        puts count
        outer = 0
        loop do
          inner = 0
          loop do
            inner += 1
            break if inner == 2
          end
          outer += 1
          break if outer == 2
        end
        puts outer
        position = 0
        loop do
          message = case position
          when 2 then break
          else "again"
          end
          puts message
          position += 1
        end
        while outer < 10
          break if outer == 2
          outer += 1
        end
        until outer > 10
          break
        end
        puts outer
      RUBY

      rejects(path, "value = case 1\nwhen 1 then 2\nend\n", "case expression requires else")
      rejects(path, "limit = 2\ncase 1\nwhen 0..limit then puts 1\nend\n", "literal")
      rejects(path, "case 1\nwhen \"1\" then puts 1\nend\n", "Type mismatch")
      rejects(path, "loop do\n  break 1 if true\n  break \"different\"\nend\n", "loop break value")
      rejects(path, "while true\n  break 1\nend\n", "break with a value requires loop")
      rejects(path, "loop do\n  [1].each_with_index { |item, index| break }\n  break\nend\n", "break in a callback block")

      repl = RustyRuby::ReplCompiler.new(File.join(directory, "session.rb"))
      cell = repl.prepare("number = 2\n")
      repl.commit(cell)
      cell = repl.prepare("label = case number\nwhen 1, 2 then \"crew\"\nelse \"other\"\nend\n")
      raise "REPL did not compile subject case" unless cell.rust.include?("r2r_case")
      repl.commit(cell)
      cell = repl.prepare("loop do\n  break if number == 2\nend\n")
      raise "REPL did not compile loop break" unless cell.rust.include?("break ();")
    end

    puts "CRuby parity and REPL compilation: subject case, loop, and scoped break passed."
  end
end

ControlIdiomVerification.run
