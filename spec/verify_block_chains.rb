require "open3"
require "rbconfig"
require "tmpdir"
require_relative "../lib/rustyruby/commands"
require_relative "../lib/rustyruby/repl_compiler"

module BlockChainVerification
  ROOT = File.expand_path("..", __dir__)
  CLI = [RbConfig.ruby, File.join(ROOT, "bin/rustyrb")].freeze

  module_function

  def run
    Dir.mktmpdir("rustyruby-block-chains-") do |directory|
      path = File.join(directory, "main.rb")
      verify_parity(path)
      verify_diagnostics(path)
      verify_repl(File.join(directory, "session.rb"))
    end
    puts "CRuby tap, then, and yield_self parity, aliasing, diagnostics, and REPL compilation passed."
  end

  def verify_parity(path)
    File.write(path, <<~'RUBY')
      def observed
        puts "receiver"
        10
      end
      value = 100
      total = 0
      answer = observed.tap do |value|
        temporary = value + 1
        puts temporary
        total += value
        value = 99
        puts value
      end.then do |number|
        increment = 2
        number + increment
      end
      puts answer
      puts value
      puts total
      puts 2.then { |number| total = total + number }
      puts total
      puts 3.yield_self { |number| number * 2 }
      p nil.tap { |value| puts value.nil? }.then { |value| value.nil? }
      p(9.then { |number| })

      list = [1]
      aliased = (list.tap do |items|
        items << 2
        items = [40]
        items << 41
      end)
      aliased << 3
      p list
      returned = list.then { |items| items << 4 }
      returned << 5
      p list
      captured = 0.then { |number| list }
      captured << 6
      p list
      captured_append = 7.then { |number| list << number }
      captured_append << 8
      p list
      p [].tap { |items| items << 7 }.tap { |items| items << 8 }
      puts list.tap { |items| items << 9 }, list.tap { |items| items << 10 }

      original = [10]
      retained = original.tap do |items|
        original = [20]
        items << 11
      end
      p original
      p retained

      counts = {}.tap { |hash| hash[:seen] = 1 }
      carry = counts.tap { |hash| hash[:seen] += 1 }
      carry[:later] = 3
      puts counts.fetch(:seen)
      puts counts.fetch(:later)
      puts counts.then { |hash| hash.fetch(:seen) + hash.fetch(:later) }

      class Counter
        attr_reader :count
        def initialize(count)
          @count = count
        end
        def increment(amount)
          @count = @count + amount
        end
      end
      counter = Counter.new(1)
      returned_counter = counter.tap do |entry|
        entry.increment(2)
        entry = Counter.new(100)
        entry.increment(50)
      end
      returned_counter.increment(4)
      puts counter.count
      puts counter.then { |entry| entry.count }
    RUBY
    expected, ruby_error, ruby_status = Open3.capture3(RbConfig.ruby, path)
    output, error, status = Open3.capture3(*CLI, "run", path)
    raise "CRuby fixture failed: #{ruby_error}" unless ruby_status.success?
    raise "native block chains failed: #{error}" unless status.success?
    raise "block chain parity differs: #{expected.inspect} != #{output.inspect}" unless output == expected
  end

  def verify_diagnostics(path)
    {
      "1.tap" => "tap requires a block with one simple parameter",
      "1.then(&:to_s)" => "then requires a block with one simple parameter",
      "1.tap(2) { |value| value }" => "tap takes no arguments",
      "1.then { _1 + 2 }" => "simple block parameters",
      "1.then { |a, b| a }" => "simple block parameters",
      "1.tap { |number| next number }" => "next in a tap block is unsupported",
      "def sample; 1.then { |number| return number }; end; sample" => "return in a then block is unsupported",
      "def sample(values); values.tap { |items| items << 2 }; end; sample([1])" => "cannot preserve the identity of this borrowed Array",
      "def sample(values); 1.then { |number| values }; end; sample([1])" => "cannot preserve the identity of this borrowed Array as a block result",
      "[].then { |values| 1 }" => "cannot infer then collection element types"
    }.each do |input, expected|
      File.write(path, input + "\n")
      begin
        RustyRuby::Application.new(path).compile
        raise "accepted #{input}"
      rescue RustyRuby::Unsupported => problem
        raise "wrong diagnostic for #{input}: #{problem.message}" unless problem.message.include?(expected)
      end
    end
  end

  def verify_repl(path)
    compiler = RustyRuby::ReplCompiler.new(path)
    compiler.commit(compiler.prepare("values = [1]\n"))
    tap = compiler.prepare("alias_values = values.tap { |items| items << 2 }\n")
    raise "REPL tap lost shared Array" unless tap.local_types[:alias_values] == [:shared, [:vec, :int]]
    raise "REPL tap leaked its parameter" if tap.local_types.key?(:items)
    compiler.commit(tap)
    then_cell = compiler.prepare("result = alias_values.then { |items| items.length }\n")
    raise "REPL then lost block result type" unless then_cell.local_types[:result] == :int
  end
end

BlockChainVerification.run
