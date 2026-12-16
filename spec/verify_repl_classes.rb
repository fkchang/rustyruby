require "open3"
require "rbconfig"
require "tmpdir"
require_relative "../lib/rustyruby/commands"

module ReplClassChecks
  CLI = [RbConfig.ruby, File.expand_path("../bin/rustyrb", __dir__)]
  COUNTER = <<~'RUBY'
    class Counter
      attr_reader :value
      def initialize(value)
        @value = value
      end
      def score
        @value * 2
      end
      def plus(amount)
        @value + amount
      end
      def quadruple
        self.score * 2
      end
    end
  RUBY

  def self.rejects(compiler, source, message)
    begin
      compiler.prepare(source)
    rescue RustyRuby::Unsupported => error
      raise "wrong diagnostic: #{error.message}" unless error.message.include?(message)
      return
    end
    raise "accepted unsupported input: #{source}"
  end

  def self.compiler_checks
    Dir.mktmpdir("rustyruby-repl-classes-") do |directory|
      compiler = RustyRuby::ReplCompiler.new(File.join(directory, "session.rb"))
      raise "class not recognized as incomplete" unless compiler.incomplete?("class Counter\n")
      cell = compiler.prepare(COUNTER)
      raise "unused class materialized before construction" if cell.rust.include?("struct O_Counter")
      compiler.commit(cell)
      cell = compiler.prepare("counter = Counter.new(12)")
      raise "class type not emitted" unless cell.rust.include?("struct O_Counter")
      compiler.commit(cell)
      cell = compiler.prepare("puts counter.score")
      raise "live type redefined" if cell.rust.include?("struct O_Counter")
      raise "new method missing" unless cell.rust.include?("fn obj_Counter_rule_score")
      compiler.commit(cell)
      cell = compiler.prepare("puts counter.plus(3)")
      raise "old definitions resent" if cell.rust.include?("struct O_Counter") || cell.rust.include?("fn obj_Counter_rule_score")
      compiler.commit(cell)
      rejects(compiler, COUNTER, "class reopening/redefinition")
      rejects(compiler, "other = Counter.new(\"wrong\")", "inconsistent constructor field types")
      rejects(compiler, "puts counter.plus(\"wrong\")", "Expected Integer for argument amount to plus, received String")
      rejects(compiler, "class Child < Counter\nend", "inheritance")
      rejects(compiler, "puts File.open(\"unrelated\")", "unsupported call open")
      raise "accepted instance lost after rejection" unless compiler.prepare("puts counter.value").rust.include?("v_counter")
    end
    puts "Class compiler: definitions emitted once; deferred methods added without replacing live types; rejected edits preserve state."
  end

  def self.live_checks
    engine = ENV.fetch("RUSTYRUBY_EVCXR") { abort "Set RUSTYRUBY_EVCXR to evcxr 0.23.x for live class checks." }
    input = <<~'RUBY'
      def initial(value)
        puts "CONSTRUCTED"
        value
      end
    RUBY
    input += COUNTER.sub("@value = value", "@value = initial(value)")
    input += <<~'RUBY'
      counter = Counter.new(12)
      puts counter.value
      puts counter.score
      other = Counter.new(5)
      puts other.score
      puts counter.plus(3)
      puts counter.quadruple
      puts counter.score
      def report(item)
        item.score + 1
      end
      puts report(counter)
      class Label
        def initialize(text)
          @text = text
        end
        def message
          "label: #{@text}"
        end
      end
      label = Label.new("alpha")
      puts label.message
      puts counter.score
      class Banner
        def text
          "hello"
        end
      end
      banner = Banner.new
      puts banner.text
      class Counter
        def score
          @value * 3
        end
      end
      puts counter.score
      wrong = Label.new(7)
      puts counter.plus("wrong")
      puts counter.value
      class Child < Counter
      end
      puts other.value
      \reset
    RUBY
    input += COUNTER
    input += "counter = Counter.new(4)\nputs counter.score\n\\quit\n"
    out, err, status = Open3.capture3(*CLI, "repl", "--evcxr", engine, stdin_data: input)
    expected = "CONSTRUCTED\n12\n24\nCONSTRUCTED\n10\n15\n48\n24\n25\nlabel: alpha\n24\nhello\n24\n12\n5\nSession reset; previous statements will not be replayed.\n8\n"
    printed = out.lines.reject { |line| line.start_with?("=> ") }.join
    raise "class session failed: #{out.inspect}\n#{err}" unless status.success? && printed == expected
    ["class reopening/redefinition", "inconsistent constructor field types", "Expected Integer for argument amount to plus, received String", "inheritance"].each do |message|
      raise "missing diagnostic #{message}: #{err}" unless err.include?(message)
    end
    raise "backend lost a live instance: #{err}" if err.match?(/Native evaluation failed|Runtime error:/) || err.include?("was lost")
    puts "Live Evcxr: multiple instances/classes, readers, methods with arguments, constructor effects once, rejection recovery, and reset passed."
  end
end

ReplClassChecks.compiler_checks
ReplClassChecks.live_checks
