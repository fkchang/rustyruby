require "open3"
require "tmpdir"
require "rbconfig"
require_relative "../lib/rustyruby/commands"
require_relative "../lib/rustyruby/repl_compiler"

cli = [RbConfig.ruby, File.expand_path("../bin/rustyrb", __dir__)]
source = <<~'SOURCE'
  scores = [72, 91, 85]
  puts scores.sum
  puts scores.sum(10)
  puts scores.sum(0.5)
  puts scores.count
  puts scores.count { |score| score >= 80 }
  puts scores.any? { |score| score >= 90 }
  puts scores.all? { |score| score.positive? }
  puts scores.none? { |score| score.zero? }
  puts [].sum
  puts [].sum(1.5)
  puts [].count
  puts [].any?
  puts [].all?
  puts [].none?
  empty = scores.select { |score| false }
  puts empty.count { |score| score.positive? }
  puts empty.any? { |score| score.positive? }
  puts empty.all? { |score| score.positive? }
  puts empty.none? { |score| score.positive? }
  puts [1.5, 2.5, -0.5].sum
  puts [1.5].select { |value| false }.sum(0.0)
  puts [true, false].any?
  puts [true, false].all?
  puts [false, false].none?
  def visit(value)
    puts "visit #{value}"
    value > 1
  end
  puts [0, 2, 3].any? { |value| visit(value) }
  puts [2, 0, 3].all? { |value| visit(value) }
  puts [0, 2, 3].none? { |value| visit(value) }
  puts [0, 2, 3].count { |value| visit(value) }
  values = [1]
  alias_values = values
  any_answer = values.any? do |value|
    alias_values << 2 if value == 1
    value == 2
  end
  puts any_answer
  puts values.count
  all_answer = values.all? do |value|
    values = [-1]
    value.positive?
  end
  puts all_answer
  puts values.sum
  puts alias_values.sum
  items = [1]
  puts items.sum(if true; items << 2; 10; else; 0; end)
  puts items.sum(if true; items = [10]; 0; else; 0; end)
  puts items.sum
  words = ["a", "b"]
  puts words.count { |word| word += "!"; word.include?("!") }
  puts words.join
  seen = 0
  puts scores.count { |score| seen += 1; score.odd? }
  puts seen
  optional = {a: 1}
  puts [optional[:a], optional[:missing]].count { |value| value.nil? }
  puts [["a"], ["b"]].all? { |row| row.join.length == 1 }
  def numbers
    puts "numbers"
    [1, 2]
  end
  def initial
    puts "initial"
    4
  end
  puts numbers.sum(initial)
  [-3, -2, 0, 1, -9223372036854775808, 9223372036854775807].each do |value|
    puts value.even?
    puts value.odd?
    puts value.zero?
    puts value.positive?
  end
  puts scores.any? { true }
SOURCE
Dir.mktmpdir("rustyruby-aggregation-") do |directory|
  path = File.join(directory, "main.rb")
  File.write(path, source)
  expected, ruby_err, ruby_status = Open3.capture3(RbConfig.ruby, path)
  out, err, status = Open3.capture3(*cli, "run", path)
  raise "aggregation parity failed:\n#{out}\n#{err}\nCRuby:\n#{expected}\n#{ruby_err}" unless status.success? && ruby_status.success? && out == expected && err == ruby_err
  File.write(path, 'puts [1.0e16, 1.0, -1.0e16].sum; puts [1.0].select { |value| false }.sum')
  out, err, status = Open3.capture3(*cli, "run", path)
  raise "float sum contract changed: #{out}\n#{err}" unless status.success? && out == "0.0\n0.0\n"
  ruby_out, _, _ = Open3.capture3(RbConfig.ruby, path)
  raise "Ruby float reference changed" unless ruby_out == "1.0\n0\n"
  File.write(path, 'puts [9223372036854775807, 1].sum')
  _, err, status = Open3.capture3(*cli, "run", path)
  raise "integer sum overflow unchecked: #{err}" unless !status.success? && err.include?("integer sum outside i64 range")
  puts "Aggregation: CRuby parity, short-circuit visits, alias mutation, initializer order, empty values, integer boundaries, and explicit float/overflow contracts passed."

  compiler = RustyRuby::ReplCompiler.new(File.join(directory, "session.rb"))
  compiler.commit(compiler.prepare('scores = [1, 2]'))
  compiler.commit(compiler.prepare('words = ["a"]'))
  compiler.commit(compiler.prepare('number = 1'))
  raise "sum completion missing" unless compiler.completion.candidates("scores.su") == ["scores.sum"]
  raise "sum block completion missing on strings" unless compiler.completion.candidates("words.su") == ["words.sum"]
  raise "predicate completion missing" unless compiler.completion.candidates("number.ev") == ["number.even?"]
  {
    'scores.any? { |value| value }' => "Expected Boolean",
    'scores.all?' => "Array<Boolean>",
    'scores.count(1)' => "no item or pattern argument",
    'words.sum' => "Array<Integer> or Array<Float>",
    'scores.sum { |value| value.odd? }' => "sum block must return Integer or Float",
    'scores.sum("bad")' => "initializer must be Integer or Float",
    '1.5.positive?' => "Expected Integer",
    'scores.any? { |value| next; true }' => "return/next/break",
    'r = Result.of(Boolean, String).ok(true); scores.any? { |value| r.expect("bad") }' => "cannot consume an outer Result"
  }.each do |input, message|
    begin
      compiler.prepare(input)
      raise "accepted invalid aggregation #{input}"
    rescue RustyRuby::Unsupported => error
      raise "wrong diagnostic: #{error.message}" unless error.message.include?(message)
    end
  end
  puts "Aggregation diagnostics and type-specific completion passed."

  if (engine = ENV["RUSTYRUBY_EVCXR"])
    input = <<~'SOURCE'
      scores = [72, 91, 85]
      scores.sum
      scores.count { |score| score >= 80 }
      scores.any? { |score| score >= 90 }
      scores.all? { |score| score.positive? }
      scores.none? { |score| score.zero? }
      scores.any? { |score| score }
      scores.count
      values = [1]
      alias_values = values
      values.any? { |value| alias_values << 2 if value == 1; value == 2 }
      values
      [9223372036854775807, 1].sum
      _
      \quit
    SOURCE
    expected = <<~'OUTPUT'
      => [72, 91, 85]
      => 248
      => 2
      => true
      => true
      => true
      => 3
      => [1]
      => [1]
      => true
      => [1, 2]
      => nil
    OUTPUT
    out, err, status = Open3.capture3(*cli, "repl", "--evcxr", engine, stdin_data: input)
    raise "live aggregation failed:\n#{out}\n#{err}" unless status.success? && out == expected && err.include?("Expected Boolean") && err.include?("Runtime error: integer sum outside i64 range") && err.include?("Session reset") && !err.include?("Native evaluation failed")
    puts "Live aggregation: persistence, strict Boolean predicates, alias appends, rejection recovery, and checked-overflow reset passed."
  end
end
