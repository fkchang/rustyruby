require "open3"
require "tmpdir"
require "rbconfig"
require_relative "../lib/rustyruby/commands"
require_relative "../lib/rustyruby/repl_compiler"

module HashOperationChecks
  CLI = [RbConfig.ruby, File.expand_path("../bin/rustyrb", __dir__)]
  SOURCE = <<~'APP'
    def observed(value)
      puts value
      value
    end
    def resolve(key, old, incoming)
      puts key
      old + incoming
    end
    base = {"a" => 1, "b" => 2}
    copy = base.merge
    copy["a"] = 99
    p base
    p copy
    p base.merge({"a" => 4, "c" => 8}, {"a" => 2, "d" => 9})
    p base.merge({"a" => observed(4)}, {"a" => observed(8)}) { |k, left, right| resolve(k, left, right) }
    p base.slice("b", "missing", "a", "b")
    p base.slice
    p base.transform_values { |value| value * 2 }
    p base.transform_keys { |key| key.upcase }
    p base.transform_values(&:even?)
    p base.transform_keys(&:length)
    p base.transform_keys(&:upcase).transform_values(&:to_s).slice("B")
    p base.merge({})
    p({}.merge(base))
    flags = {guard: false, lookout: true}
    p flags.merge(lookout: false).values
    p flags.merge(lookout: nil).compact.values
    p base.merge({"a" => nil}).compact
    p flags.slice(:guard, :missing).values
    p flags.transform_keys(&:to_s)
    p flags.transform_values(&:to_s).values
    counts = Hash.new(42)
    counts[:crew] = 3
    p counts.merge(crew: 9)[:absent]
    p counts.compact[:absent]
    p counts.slice(:crew)[:absent]
    p counts.transform_values { |n| n + 1 }[:absent]
    p counts.transform_keys(&:to_s)["absent"]
    names = {"RUSTY" => 1, "DANNY" => 2, "rusty" => 3}
    p names.transform_keys(&:downcase)
    p names
    readings = {lobby: false, roof: nil, vault: true}
    p readings.compact.values
    p flags.merge(readings).compact.values
    p readings.merge(flags).compact.values
    p readings.merge(flags, {vault: false}).compact.values
    p readings.key?(:roof)
    p readings[:roof].nil?
    p readings.dig(:roof).nil?
    p readings.fetch(:roof, true)
    p readings.fetch(:missing, true)
    readings[:vault] = nil
    readings[:roof] = false
    p readings.compact.values
    p({closed: 0, unknown: nil}.compact.values.sum)
    p({"one" => "1", "two" => "?"}.transform_values { |s| Integer(s, 10, exception: false) }.compact)
    crew = {driver: {hours: 4}}
    selected = crew.slice(:driver).merge({})
    member = selected.fetch(:driver)
    member[:hours] = 9
    p crew.dig(:driver, :hours)
    p crew.transform_values { |record| record.fetch(:hours) }.values
    p crew[:driver]&.slice(:hours)&.values
    p crew[:absent]&.merge(hours: 7)
  APP

  def self.verify
    Dir.mktmpdir("hash-operations-") do |directory|
      path = File.join(directory, "main.rb")
      File.write(path, SOURCE)
      reference, errors, status = Open3.capture3(RbConfig.ruby, path)
      raise errors unless status.success?
      actual, errors, status = Open3.capture3(*CLI, "run", path)
      raise errors unless status.success?
      raise "CRuby #{reference.inspect} vs native #{actual.inspect}" unless actual == reference
      compiler = RustyRuby::ReplCompiler.new(File.join(directory, "session.rb"))
      compiler.commit(compiler.prepare("counts = {shifts: 4}"))
      compiler.commit(compiler.prepare("empty = Hash.of(Symbol, Integer).new"))
      cell = compiler.prepare("empty.merge(counts).transform_keys(&:to_s).transform_values(&:even?).slice('shifts')")
      raise "wrong result type" unless cell.local_types[cell.result_name] == [:shared, [:hash, :string, :bool, false]]
      {
        'counts.merge(1)' => "expects a Hash",
        'counts.merge({"key" => 2})' => "merge key",
        'counts.merge(shifts: "x")' => "merge value",
        'counts.merge(counts) { |key, old, new_value| false }' => "merge conflict result",
        'counts.slice(1)' => "slice key",
        'counts.transform_values' => "expected a block",
        'counts.transform_keys { |k| false }' => "hash key",
        'counts.transform_values { |v| [v] }' => "hash value"
      }.each do |input, expected|
        begin
          compiler.prepare(input)
          raise "accepted #{input}"
        rescue RustyRuby::Unsupported => error
          raise unless error.message.include?(expected)
        end
      end
    end
    puts "Hash operations matched CRuby for order, conflicts, defaults, copies and nesting. REPL types and diagnostics passed."
  end
end

HashOperationChecks.verify
