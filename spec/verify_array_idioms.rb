require "open3"
require "tmpdir"
require "rbconfig"
require_relative "../lib/rustyruby/commands"
require_relative "../lib/rustyruby/repl_compiler"

ruby = RbConfig.ruby
cli = [ruby, File.expand_path("../bin/rustyrb", __dir__)]
source = <<~'SOURCE'
  scores = [4, -2, 3, 4, 0, 1, 3, 7]
  p scores.filter(&:positive?).uniq.sort.reverse.take(5)
  p scores
  p scores.filter { |score| score.positive? }
  p scores.detect { |score| score.odd? }
  p scores.detect(&:positive?)
  p scores.select { |score| score.positive? }.first
  p scores.last
  p scores.min
  p scores.max
  empty = scores.filter { |score| score > 100 }
  p empty.first
  p empty.last
  p empty.min
  p empty.max
  p empty.take(5)
  p empty.reverse
  p empty.uniq
  p empty.sort
  p ["b", "a", "b"].uniq.sort
  p [true, false, true].uniq
  p scores.take(0)
  p scores.take(100)
SOURCE

Dir.mktmpdir("rustyruby-array-idioms-") do |directory|
  path = File.join(directory, "main.rb")
  File.write(path, source)
  expected, ruby_error, ruby_status = Open3.capture3(ruby, path)
  output, error, status = Open3.capture3(*cli, "run", path)
  raise "array parity failed:\n#{output}\n#{error}\nCRuby:\n#{expected}\n#{ruby_error}" unless
    status.success? && ruby_status.success? && output.b == expected.b && error == ruby_error

  compiler = RustyRuby::ReplCompiler.new(File.join(directory, "session.rb"))
  compiler.commit(compiler.prepare("scores = [4, -2, 3, 4, 0, 1, 3, 7]"))
  top = compiler.prepare("top = scores.filter(&:positive?).uniq.sort.reverse.take(5)")
  raise "missing REPL type: #{top.local_types.inspect}" unless top.local_types[:top] == [:shared, [:vec, :int]]
  compiler.commit(top)
  compiler.commit(compiler.prepare("empty = scores.filter { |score| score > 100 }"))
  minimum = compiler.prepare("minimum = empty.min")
  raise "missing empty option type" unless minimum.local_types[:minimum] == [:option, :int]
  %w[detect filter first last max min reverse sort take uniq].each do |name|
    raise "missing #{name} completion" unless compiler.completion.candidates("scores.#{name}").include?("scores.#{name}")
  end
  {
    'scores.take("2")' => "Expected Integer for take count",
    'scores.sort(&:positive?)' => "&:predicate is supported only for Array",
    'scores.filter(&:to_s)' => "Expected Boolean for filter predicate, received String",
    'scores.detect(&:to_s)' => "Expected Boolean for detect predicate, received String",
    'scores.first(2)' => "first takes no arguments",
    'scores.min(2)' => "min takes no arguments",
    'scores.uniq { |score| score }' => "uniq does not accept a block",
    'empty.filter(&:to_s)' => "Expected Boolean for filter predicate, received String"
  }.each do |input, message|
    begin
      compiler.prepare(input)
      raise "accepted #{input}"
    rescue RustyRuby::Unsupported => problem
      raise "wrong diagnostic for #{input}: #{problem.message}" unless problem.message.include?(message)
    end
  end
  File.write(path, "p [1, 2].take(-1)\n")
  output, error, status = Open3.capture3(*cli, "run", path)
  raise "negative take was accepted: #{output} #{error}" if status.success? || !error.include?("negative array take count")
  puts "Array idioms matched CRuby; REPL types, completion, diagnostics, and negative take passed."
end
