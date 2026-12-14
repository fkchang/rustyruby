require "open3"
require "tmpdir"
require "rbconfig"
require_relative "../lib/rustyruby/commands"
require_relative "../lib/rustyruby/repl_compiler"

ruby = RbConfig.ruby
cli = [ruby, File.expand_path("../bin/rustyrb", __dir__)]
source = <<~'SOURCE'
  scores = [4, -1, 4, 2, -1, 0]
  p scores.reduce(10) { |total, score| total + score }
  p scores.inject(10) { |total, score| total + score }
  p scores.tally
  p scores.partition { |score| score.positive? }
  p scores.each_with_object([]) { |score, out| out << score if score.positive? }
  words = ["cat", "owl", "cat"]
  p words.tally
  p words.each_with_object({}) { |word, index| index[word] = word.length }
  existing = {"seed" => 1}
  returned = words.each_with_object(existing) { |word, index| index[word] = word.length }
  returned["extra"] = 5
  p existing
  p returned
  p scores
  empty = scores.select { |score| score > 100 }
  p empty.reduce(7) { |total, score| total + score }
  p empty.tally
  p empty.partition { |score| score.positive? }
  p empty.each_with_object([]) { |score, out| out << score }
  p empty.each_with_object({}) { |score, index| index[score] = score * 2 }
SOURCE

Dir.mktmpdir("rustyruby-accumulators-") do |directory|
  path = File.join(directory, "main.rb")
  File.write(path, source)
  expected, ruby_error, ruby_status = Open3.capture3(ruby, path)
  output, error, status = Open3.capture3(*cli, "run", path)
  raise "accumulator parity failed:\n#{output}\n#{error}\nCRuby:\n#{expected}\n#{ruby_error}" unless
    status.success? && ruby_status.success? && output.b == expected.b && error == ruby_error

  compiler = RustyRuby::ReplCompiler.new(File.join(directory, "session.rb"))
  compiler.commit(compiler.prepare("scores = [4, -1, 4, 2, -1, 0]"))
  compiler.commit(compiler.prepare("counts = scores.tally"))
  compiler.commit(compiler.prepare("groups = scores.partition { |score| score.positive? }"))
  compiler.commit(compiler.prepare("sum = scores.reduce(0) { |total, score| total + score }"))
  builder = compiler.prepare("positives = scores.each_with_object([]) { |score, out| out << score if score.positive? }")
  raise "missing Array builder type: #{builder.local_types.inspect}" unless builder.local_types[:positives] == [:shared, [:vec, :int]]
  compiler.commit(builder)
  hash_builder = compiler.prepare("labels = scores.each_with_object({}) { |score, index| index[score] = score * 2 }")
  raise "missing Hash builder type: #{hash_builder.local_types.inspect}" unless hash_builder.local_types[:labels] == [:shared, [:hash, :int, :int, false]]
  compiler.commit(hash_builder)
  compiler.commit(compiler.prepare("existing = {0 => 1}"))
  compiler.commit(compiler.prepare("updated = scores.each_with_object(existing) { |score, index| index[score] = score * 2 }"))
  %w[reduce inject tally partition each_with_object].each do |name|
    raise "missing #{name} completion" unless compiler.completion.candidates("scores.#{name}").include?("scores.#{name}")
  end
  {
    'scores.reduce { |total, score| total + score }' => 'requires one initial value',
    'scores.inject(0) { |score| score }' => 'expected 2 simple block parameters',
    'scores.reduce(0) { |total, score| "bad" }' => 'Expected Integer for reduce block result',
    'scores.tally(1)' => 'tally takes no arguments or block',
    'scores.partition' => 'partition requires a block',
    'scores.partition { |score| score }' => 'Expected Boolean for partition predicate',
    'scores.each_with_object([])' => 'each_with_object requires a block',
    'scores.each_with_object(0) { |score, out| out }' => 'supports an empty Array, empty Hash, or existing typed Hash initializer',
    'scores.each_with_object([]) { |score, out| out = [score] }' => 'cannot rebind its accumulator parameter',
    'scores.each_with_object([]) { |score, out| score }' => 'cannot infer each_with_object accumulator element types'
  }.each do |input, message|
    begin
      compiler.prepare(input)
      raise "accepted #{input}"
    rescue RustyRuby::Unsupported => problem
      raise "wrong diagnostic for #{input}: #{problem.message}" unless problem.message.include?(message)
    end
  end
  puts "Array accumulators matched CRuby; REPL types, completion, and diagnostics passed."
end
