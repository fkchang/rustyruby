require "open3"
require "rbconfig"
require "tmpdir"
require_relative "../lib/rustyruby/commands"
require_relative "../lib/rustyruby/repl_compiler"

cli = [RbConfig.ruby, File.expand_path("../bin/rustyrb", __dir__)]
source = <<~'SOURCE'
  values = [1, 2, 3, 4, 5]
  stored = values.each
  alias_cursor = stored
  p stored.next
  p alias_cursor.next
  p stored.to_a
  p stored.each.map { |value| value * 2 }
  p stored.next
  alias_cursor.rewind
  p stored.next
  values << 6
  p stored.entries
  first_values = stored.each { |value| puts value if value < 3 }
  first_values << 7
  p values
  values = [9]
  p stored.to_a
  p values.each.to_a

  words = ["elm", "oak", "ash", "fir", "yew"]
  slices = words.each_slice(2)
  p slices.next
  p slices.with_index(-2).to_a
  p slices.next
  p slices.next
  p words.each_slice(2).map(&:length)
  p words.each_slice(2).map { |left, right| [left, right] }
  p words.each_cons(2).map { |left, right| left + right }
  p words.each_cons(2).with_index(5).map { |(left, right), index| "#{index}:#{left}/#{right}" }
  p words.each_cons(9).to_a
  p words.each_cons(2) { |left, right| puts left + right }
  p words.each_slice(2) { |slice| p slice }
  p words.to_enum(:each_slice, 3).entries
  p words.enum_for.to_a
  p words.each_with_index.to_a
  p words.each.with_index(nil).each_with_index.to_a
  p words.each.with_index(9223372036854775807).next
  original = [1, 2, 3]
  returned = original.each_slice(2) {}
  returned << 4
  p original
  returned = original.each_cons(2) {}
  returned << 5
  p original

  numbers = [3, 6, 7, 10, 11]
  p numbers.each_slice(2).map(&:sum)
  p numbers.select { |value| value > 5 }.each_cons(2).map { |left, right| right - left }
  p numbers.map.with_index(4) { |value, index| value + index }
  p numbers.collect.with_index { |value, index| value - index }
  p numbers.each.with_index(1).select { |value, index| index > 2 }
  p numbers.each.with_index(1).reject { |value, index| index > 2 }
  p numbers.each.with_index(1).filter_map { |value, index| value * index if index > 2 }
  p numbers.each.with_index(1).collect { |value| value + 1 }
  p numbers.each.map.each { |value| value - 1 }

  live = [1, 2, 3, 4]
  windows = live.each_cons(2)
  p windows.next
  live[1] = 9
  p windows.next
  live << 5
  p windows.next
  p windows.next
  windows.rewind
  p windows.next
  blank = numbers.select { |value| value < 0 }
  p blank.each.to_a
  p blank.each_slice(2).to_a
  p blank.each_cons(2).with_index.to_a
SOURCE

Dir.mktmpdir("rustyruby-enumerators-") do |directory|
  path = File.join(directory, "main.rb")
  File.write(path, source)
  expected, ruby_error, ruby_status = Open3.capture3(RbConfig.ruby, path)
  actual, error, status = Open3.capture3(*cli, "run", path)
  unless ruby_status.success? && status.success? && actual == expected && error == ruby_error
    raise "Enumerator parity failed:\n#{actual}\n#{error}\nCRuby:\n#{expected}\n#{ruby_error}"
  end
  puts "Enumerators matched CRuby for cursors, live Array sources, windows, indexing, block return values, and pipelines."

  {
    'items = [1].each; items.next; items.next' => "StopIteration: iteration reached an end",
    'size = 0; [1].each_cons(size).to_a' => "ArgumentError: Array#each_cons requires a positive size",
    '[1, 2].each.with_index(9223372036854775807).to_a' => "iteration index outside i64 range"
  }.each do |input, message|
    File.write(path, input)
    _, error, status = Open3.capture3(*cli, "run", path)
    raise "missing runtime diagnostic for #{input}:\n#{error}" unless !status.success? && error.include?(message)
  end

  compiler = RustyRuby::ReplCompiler.new(File.join(directory, "session.rb"))
  statements = [
    'values = [1, 2, 3]',
    'stored = values.each',
    'alias_cursor = stored',
    'alias_cursor.next',
    'stored.to_a',
    'values << 4',
    'stored.next',
    'stored.rewind',
    'values.each_cons(2).with_index(10).map { |(left, right), index| left + right + index }'
  ]
  statements.each { |input| compiler.commit(compiler.prepare(input)) }
  {
    'values.each_slice(0)' => "requires a positive size",
    'values.each_cons(2.0)' => "Expected Integer for Array#each_cons size",
    'stored.with_index("start")' => "Expected Integer for with_index offset",
    'values.to_enum(:reverse_each)' => "literal symbol naming a supported Array enumeration method",
    'stored.filter_map' => "requires a block",
    'stored.lazy' => "unsupported call lazy",
    'stored.next(1)' => "takes no arguments or block"
  }.each do |input, message|
    begin
      compiler.prepare(input)
      raise "accepted unsupported Enumerator call #{input}"
    rescue RustyRuby::Unsupported => diagnostic
      raise "wrong diagnostic for #{input}: #{diagnostic.message}" unless diagnostic.message.include?(message)
    end
  end
  puts "Enumerator runtime failures and source diagnostics passed."

  if (engine = ENV["RUSTYRUBY_EVCXR"])
    input = <<~'SOURCE'
      values = [1, 2]
      items = values.each
      cursor = items
      cursor.next
      values << 3
      items.to_a
      items.next
      cursor.rewind
      items.next
      items.each {}
      _.each_cons(2).map(&:sum)
      \quit
    SOURCE
    expected = <<~'OUTPUT'
      => [1, 2]
      => #<Enumerator>
      => #<Enumerator>
      => 1
      => [1, 2, 3]
      => [1, 2, 3]
      => 2
      => #<Enumerator>
      => 1
      => [1, 2, 3]
      => [3, 5]
    OUTPUT
    actual, error, status = Open3.capture3(*cli, "repl", "--evcxr", engine, stdin_data: input)
    unless status.success? && actual == expected && !error.match?(/Runtime error:|Native evaluation failed|Unsupported feature:/)
      raise "live REPL Enumerator check failed:\n#{actual}\n#{error}"
    end
    puts "Live REPL preserved Enumerator cursors, Array aliases, and the block return in _."
  end
end
