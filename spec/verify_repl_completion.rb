require "tmpdir"
require_relative "../lib/rustyruby/commands"
require_relative "../lib/rustyruby/repl_compiler"

Dir.mktmpdir("rustyruby-completion-") do |directory|
  path = File.join(directory, "session.rb")
  compiler = RustyRuby::ReplCompiler.new(path)
  check = ->(prefix, expected, preceding = "") do
    actual = compiler.completion.candidates(prefix, preceding)
    raise "#{preceding}#{prefix}: #{actual.inspect}, expected #{expected.inspect}" unless actual == expected
  end
  check.call("pu", ["puts"])
  check.call("Ha", ["Hash"])
  check.call(":r", [])
  check.call("_", ["_"])
  check.call("\\r", ["\\reset", "\\rust"])
  check.call("\\r", [], "puts ")
  cell = compiler.prepare(<<~SOURCE)
    score = 12
    def triple(value)
      hidden = value * 3
      hidden
    end
    class Widget
      def private_to_instance
        7
      end
    end
  SOURCE
  check.call("sco", [])
  compiler.commit(cell)
  check.call("sco", ["score"])
  check.call("tri", ["triple"], "puts ")
  check.call("Wid", ["Widget"])
  check.call("hid", [])
  check.call("val", [])
  check.call("pri", ["print"])
  check.call("__r2r", [])
  check.call("tri", [], "object.")
  check.call("object.tri", [])
  check.call("tri", [], 'puts "')
  check.call("tri", [], "# ")
  check.call("tri", ["triple"], '"#{')
  compiler.commit(compiler.prepare(<<~SOURCE))
    class Counter
      attr_reader :value
      def initialize(value)
        @value = value
      end
      def bump(amount)
        @value + amount
      end
    end
    counter = Counter.new(12)
    names = Hash.of(Symbol, String).new
    text = "hello"
    numbers = [1, 2]
    flags = [true, false]
    floats = [1.5]
    optional = names[:missing]
    span = (0..2)
    names
  SOURCE
  check.call("names.", %w[clear compact delete delete_if dig each each_with_index empty? fetch keep_if key? keys length merge merge! replace slice sort_by store tap then transform_keys transform_values update values yield_self].map { |name| "names.#{name}" })
  check.call("numbers.p", %w[numbers.partition numbers.pop numbers.push])
  check.call("numbers.del", %w[numbers.delete numbers.delete_at])
  check.call("numbers.sh", ["numbers.shift"])
  check.call("names.fe", ["names.fetch"])
  check.call("fe", ["fetch"], "puts names.")
  check.call("counter.", %w[counter.bump counter.tap counter.then counter.value counter.yield_self])
  check.call("Counter.n", ["Counter.new"])
  check.call("Hash.", ["Hash.new", "Hash.of"])
  check.call("text.ch", ["text.chars", "text.chomp"])
  check.call("text.up", ["text.upcase"])
  check.call("score.to", ["score.to_f", "score.to_s"])
  check.call("numbers.in", ["numbers.include?", "numbers.inject"])
  check.call("numbers.comp", ["numbers.compact", "numbers.compact!"])
  check.call("numbers.fil", ["numbers.filter", "numbers.filter_map"])
  check.call("flags.al", ["flags.all?"])
  check.call("floats.in", ["floats.inject"])
  check.call("optional.", %w[optional.nil? optional.tap optional.then optional.to_s optional.yield_self])
  check.call("optional.le", [])
  check.call("span.", %w[count detect each each_with_index filter find map reject select step sum tap then yield_self].map { |name| "span.#{name}" })
  check.call("_.fe", ["_.fetch"])
  check.call("names.fe", [], '# ')
  check.call("names.fe", [], 'puts "')
  check.call("names.fe", ["names.fetch"], '"#{')
  check.call("names.fe", [], 'side_effect().')
  check.call("names.fetch(:x).", [])
  check.call("__r2r_repl_result_1.", [])
  prepared = compiler.prepare('text = "changed"')
  check.call("_.fe", ["_.fetch"])
  compiler.commit(prepared)
  check.call("_.ch", ["_.chars", "_.chomp"])
  compiler.commit(compiler.prepare("# no new result\n"))
  check.call("_.ch", ["_.chars", "_.chomp"])
  begin
    compiler.prepare('rejected = "a" + 1')
    raise "unsupported input accepted"
  rescue RustyRuby::Unsupported
  end
  check.call("rej", [])
  check.call("sco", ["score"])
  compiler.commit(compiler.prepare("batches = numbers.each_slice(2)"))
  check.call("batches.n", ["batches.next"])
  check.call("batches.rew", ["batches.rewind"])
  check.call("batches.fl", ["batches.flat_map"])
  compiler.commit(compiler.prepare("indexed = batches.with_index(1)"))
  check.call("indexed.fl", [])
  check.call("indexed.ma", ["indexed.map"])
  compiler = RustyRuby::ReplCompiler.new(path)
  check.call("sco", [])
  check.call("Wid", [])
  check.call("tri", [])
  check.call("pu", ["puts"])
  check.call("names.fe", [])
  check.call("counter.", [])
  check.call("_.ch", [])
end
puts "Completion: committed names/types, type-specific methods, objects/readers, optionals, _, lexical filtering, rejection isolation, and reset passed."
