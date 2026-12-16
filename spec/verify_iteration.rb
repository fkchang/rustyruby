require "open3"
require "rbconfig"
require "tmpdir"
require_relative "../lib/rustyruby/commands"
require_relative "../lib/rustyruby/repl_compiler"

cli = [RbConfig.ruby, File.expand_path("../bin/rustyrb", __dir__)]
source = <<~'SOURCE'
  pending = [1, 2, 3, 4]
  queue = pending
  pending.each do |item|
    p item
    queue.delete_at(0) if item == 1
    queue.push(5) if item == 3
  end
  p pending
  values = [1]
  returned = values.each_with_index do |value, index|
    puts "#{index}:#{value}"
    values << 2 if index == 0
  end
  returned << 3
  puts values.length
  alias_values = values
  values.each_with_index do |_, index|
    alias_values << 4 if index == 0
    next if index == 0
    puts index
  end
  original = values
  returned = values.each_with_index do |value, index|
    values = [9] if index == 0
    puts value
  end
  returned << 5
  puts original.length
  puts values.fetch(0)
  first = [1]
  returned_first = first.each_with_index {}
  puts returned_first.length
  returned_first = [9]
  puts first.fetch(0)
  puts returned_first.fetch(0)
  prebound = [0]
  puts prebound.length
  second = [2]
  prebound = second.each_with_index {}
  puts prebound.length
  prebound = [8]
  puts second.fetch(0)
  puts prebound.fetch(0)
  words = ["a", "b"]
  words.each_with_index do |word, index|
    word += "!"
    index += 10
    puts "#{index}:#{word}"
  end
  puts words.join
  words.each_with_index { |word| puts word }
  words.each_with_index { puts "ignored args" }
  matrix = [["a"], ["b"]]
  matrix.each_with_index { |row, index| puts row.join }
  empty = [1].select { |value| value < 0 }
  puts empty.each_with_index { |value, index| puts "unexpected" }.length
  empty.each_with_index {}
  (-2).times { puts "unexpected" }
  0.times { puts "unexpected" }
  result = 3.times do |index|
    next if index == 1
    index += 10
    puts index
  end
  puts result
  count = 2
  returned_count = count.times { count += 1 }
  puts count
  puts returned_count
  puts 2.times { puts "tick" }
  puts 1.times {}
  puts 1.times { nil }
  limit = 1
  returned_start = (-1).upto(limit) do |value|
    puts value
    limit += 1
  end
  puts limit
  puts returned_start
  puts 3.upto(1) { puts "unexpected" }
  9223372036854775807.upto(9223372036854775807) { |value| puts value }
  (-9223372036854775808).upto(-9223372036854775808) { |value| puts value }
  def observed(value)
    puts "observed #{value}"
    value
  end
  puts observed(1).upto(observed(2)) { |value| puts value }
  def stop_early(count)
    count.times { |index| return index if index == 1 }
    -1
  end
  puts stop_early(3)
  puts stop_early(0)
  class Custom
    def times
      99
    end
  end
  puts Custom.new.times
SOURCE
Dir.mktmpdir("rustyruby-iteration-") do |directory|
  path = File.join(directory, "main.rb")
  File.write(path, source)
  expected, ruby_error, ruby_status = Open3.capture3(RbConfig.ruby, path)
  out, err, status = Open3.capture3(*cli, "run", path)
  raise "iteration parity failed:\n#{out}\n#{err}\nCRuby:\n#{expected}\n#{ruby_error}" unless status.success? && ruby_status.success? && out == expected && err == ruby_error
  puts "Iteration matched CRuby: append/alias mutation, rebinding/returns, String/index bindings, empty/negative bounds, i64 endpoints, next, early return, and evaluation order."

  compiler = RustyRuby::ReplCompiler.new(File.join(directory, "session.rb"))
  compiler.commit(compiler.prepare('values = [1]'))
  compiler.commit(compiler.prepare('count = 2'))
  raise "Array completion absent" unless compiler.completion.candidates("values.each_w") == ["values.each_with_index", "values.each_with_object"]
  raise "Integer completion absent" unless compiler.completion.candidates("count.t") == %w[count.tap count.then count.times count.to_f count.to_s]
  raise "upto completion absent" unless compiler.completion.candidates("count.u") == ["count.upto"]
  {
    'matrix = [[1]]; matrix.each_with_index { |row, index| row << 2 }' => "cannot mutate a borrowed Array",
    '3.times' => "Enumerator objects are not supported",
    '3.times(1) {}' => "requires 0 arguments",
    '1.upto(2.5) {}' => "Expected Integer for upto limit",
    '1.5.times {}' => "Expected Integer for times receiver",
    'values.each_with_index { |a, b, c| puts a }' => "at most 2 simple block parameters",
    'r = Result.of(Integer, String).ok(1); 2.times { r.expect("bad") }' => "cannot consume an outer Result"
  }.each do |input, message|
    begin
      compiler.prepare(input)
      raise "accepted unsupported iteration #{input}"
    rescue RustyRuby::Unsupported => error
      raise "wrong diagnostic: #{error.message}" unless error.message.include?(message)
    end
  end
  puts "Iteration diagnostics/completion: receiver/limit types, arity, Enumerator rejection, and Result ownership guards passed."

  if (engine = ENV["RUSTYRUBY_EVCXR"])
    input = <<~'SOURCE'
      values = [1]
      values.each_with_index { |_, index| values << 2 if index == 0 }
      _ << 3
      alias_values = values
      returned = values.each_with_index { |_, index| alias_values << 4 if index == 0 }
      returned << 5
      values
      count = 2
      count.times { |index| puts index; count += 1 }
      count
      (-1).upto(1) { |value| puts value }
      9223372036854775807.upto(9223372036854775807) { |value| puts value }
      3.times
      values
      rebound = values.each_with_index {}
      rebound = [9]
      rebound
      values
      \quit
    SOURCE
    expected = <<~'OUTPUT'
      => [1]
      => [1, 2]
      => [1, 2, 3]
      => [1, 2, 3]
      => [1, 2, 3, 4]
      => [1, 2, 3, 4, 5]
      => [1, 2, 3, 4, 5]
      => 2
      0
      1
      => 2
      => 4
      -1
      0
      1
      => -1
      9223372036854775807
      => 9223372036854775807
      => [1, 2, 3, 4, 5]
      => [1, 2, 3, 4, 5]
      => [9]
      => [9]
      => [1, 2, 3, 4, 5]
    OUTPUT
    out, err, status = Open3.capture3(*cli, "repl", "--evcxr", engine, stdin_data: input)
    raise "live iteration failed:\n#{out}\n#{err}" unless status.success? && out == expected && err.include?("Enumerator objects are not supported") && !err.match?(/Runtime error:|Native evaluation failed/)
    puts "Live REPL: direct/alias appends, receiver returns, _, persistence, bounded iteration, and rejection recovery passed."
  end
end
