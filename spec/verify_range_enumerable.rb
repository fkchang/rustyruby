require "open3"
require "tmpdir"
require "rbconfig"
require_relative "../lib/rustyruby/commands"
require_relative "../lib/rustyruby/repl_compiler"

ruby = RbConfig.ruby
cli = [ruby, File.expand_path("../bin/rustyrb", __dir__)]
source = <<~'SOURCE'
  p (1..100).select(&:even?).map { |n| n * n }.sum
  range = -3..3
  p range.map { |n| n * 2 }
  p range.select { |n| n.positive? }
  p range.filter(&:odd?)
  p range.reject(&:zero?)
  p range.find { |n| n.positive? }
  p range.detect(&:even?)
  p range.count
  p range.count { |n| n.positive? }
  p range.count(&:positive?)
  p range.sum
  p range.sum(10)
  p range
  p (1...1).map { |n| n * 2 }
  p (5..1).select(&:even?)
  p (1...5).sum
  p (5..1).count
  p (1..1000000000).sum
  indexed = []
  (1..4).each_with_index do |n, index|
    next if index == 1
    indexed << n + index
  end
  p indexed
  stepped = []
  (1..5).step(2) do |n|
    next if n == 3
    stepped << n
  end
  p stepped
  backward = []
  (5...1).step(-2) { |n| backward << n }
  p backward
  high = 9223372036854775807
  low = -9223372036854775807 - 1
  edges = []
  (high - 2..high).step(2) { |n| edges << n }
  (low + 2..low).step(-1) { |n| edges << n }
  p edges
SOURCE

Dir.mktmpdir("rustyruby-ranges-") do |directory|
  path = File.join(directory, "main.rb")
  File.write(path, source)
  expected, ruby_error, ruby_status = Open3.capture3(ruby, path)
  output, error, status = Open3.capture3(*cli, "run", path)
  raise "range parity failed:\n#{output}\n#{error}\nCRuby:\n#{expected}\n#{ruby_error}" unless
    status.success? && ruby_status.success? && output.b == expected.b && error == ruby_error

  compiler = RustyRuby::ReplCompiler.new(File.join(directory, "session.rb"))
  compiler.commit(compiler.prepare("range = 1..100"))
  chain = compiler.prepare("total = range.select(&:even?).map { |n| n * n }.sum")
  raise "wrong chain type: #{chain.local_types.inspect}" unless chain.local_types[:total] == :int
  compiler.commit(chain)
  compiler.commit(compiler.prepare("range.step(-2) { |n| n }"))
  compiler.commit(compiler.prepare("range.each_with_index { |n, index| n + index }"))
  %w[count detect each_with_index filter find map reject select step sum].each do |name|
    raise "missing #{name} completion" unless compiler.completion.candidates("range.#{name}").include?("range.#{name}")
  end
  {
    'range.select' => 'select requires a block',
    'range.map' => 'map requires a block',
    'range.select(&:to_s)' => 'Expected Boolean for Range#select predicate, received String',
    'range.map(1) { |n| n }' => 'map takes no arguments',
    'range.sum { |n| n }' => 'Range#sum accepts zero or one Integer initializer and no block',
    'range.sum("x")' => 'Expected Integer for Range#sum initializer',
    'range.count(2)' => 'Range#count takes no item or pattern argument',
    'range.step("x") { |n| n }' => 'Expected Integer for Range#step size',
    'range.step(2)' => 'step requires a block',
    'range.each_with_index' => 'each_with_index requires a block'
  }.each do |input, message|
    begin
      compiler.prepare(input)
      raise "accepted #{input}"
    rescue RustyRuby::Unsupported => problem
      raise "wrong diagnostic for #{input}: #{problem.message}" unless problem.message.include?(message)
    end
  end
  File.write(path, "(1..3).step(0) { |n| p n }\n")
  output, error, status = Open3.capture3(*cli, "run", path)
  raise "zero step accepted: #{output} #{error}" if status.success? || !error.include?('step cannot be zero')
  puts "Range Enumerable matched CRuby; REPL types, completion, diagnostics, and zero step passed."
end
