require "open3"
require "tmpdir"
require "rbconfig"
require_relative "../lib/rustyruby/commands"
require_relative "../lib/rustyruby/repl_compiler"

ruby = RbConfig.ruby
cli = [ruby, File.expand_path("../bin/rustyrb", __dir__)]
source = <<~'SOURCE'
  names = [" amy ", "Bo", ""]
  p names.map(&:upcase)
  p names.map(&:capitalize)
  p ["aaab", ""].map(&:squeeze)
  p names.map(&:split)
  p names.map(&:strip)
  p names.map(&:downcase)
  p names.map(&:length)
  p ["1.5", "bad"].map(&:to_f)
  p ["line\n", "plain"].map(&:chomp)
  p names.sort_by(&:length)
  p names.select(&:empty?)
  p names.reject(&:empty?)
  p names.find(&:empty?)
  p names.detect(&:empty?)
  p names.count(&:empty?)
  p names.any?(&:empty?)
  p names.all?(&:empty?)
  p names.none?(&:empty?)
  p names.partition(&:empty?)
  p names
  p [[1], [2]].map(&:length)
  p [[1], [2]].select(&:empty?)
  p [:one, :two].map(&:to_s)
  p [1, -2, 3].map(&:to_f)
  p [1, -2, 3].select(&:positive?)
  p (1..3).map(&:to_f)
  p (1..4).select(&:even?)
  p (1..4).count(&:odd?)
  p (1..4).find(&:positive?)
SOURCE

Dir.mktmpdir("rustyruby-symbol-blocks-") do |directory|
  path = File.join(directory, "main.rb")
  File.write(path, source)
  expected, ruby_error, ruby_status = Open3.capture3(ruby, path)
  output, error, status = Open3.capture3(*cli, "run", path)
  raise "symbol block parity failed:\n#{output}\n#{error}\nCRuby:\n#{expected}\n#{ruby_error}" unless
    status.success? && ruby_status.success? && output.b == expected.b && error == ruby_error

  compiler = RustyRuby::ReplCompiler.new(File.join(directory, "session.rb"))
  compiler.commit(compiler.prepare('names = [" amy ", "Bo", ""]'))
  compiler.commit(compiler.prepare('nums = [1, -2, 3]'))
  compiler.commit(compiler.prepare('range = 1..3'))
  {
    'caps = names.map(&:upcase)' => [:shared, [:vec, :string]],
    'titles = names.map(&:capitalize)' => [:shared, [:vec, :string]],
    'sizes = names.map(&:length)' => [:shared, [:vec, :int]],
    'sorted = names.sort_by(&:length)' => [:shared, [:vec, :string]],
    'empty_names = names.select(&:empty?)' => [:shared, [:vec, :string]],
    'count = names.count(&:empty?)' => :int,
    'groups = names.partition(&:empty?)' => [:shared, [:vec, [:vec, :string]]],
    'floats = range.map(&:to_f)' => [:shared, [:vec, :float]]
  }.each do |input, expected_type|
    cell = compiler.prepare(input)
    name = input.split('=').first.strip.to_sym
    raise "wrong REPL type for #{input}: #{cell.local_types.inspect}" unless cell.local_types[name] == expected_type
    compiler.commit(cell)
  end
  {
    'names.map(&:swapcase)' => '&:method swapcase is not supported for String',
    'nums.map(&:upcase)' => '&:method upcase is not supported for Integer',
    'names.select(&:length)' => 'Expected Boolean for select predicate',
    'names.sort_by(&:empty?)' => 'sort_by key must be an integer or String',
    'range.select(&:upcase)' => '&:method upcase is not supported for Integer',
    'names.partition(&:length)' => 'Expected Boolean for partition predicate'
  }.each do |input, message|
    begin
      compiler.prepare(input)
      raise "accepted #{input}"
    rescue RustyRuby::Unsupported => problem
      raise "wrong diagnostic for #{input}: #{problem.message}" unless problem.message.include?(message)
    end
  end
  puts "Symbol blocks matched CRuby; REPL types and unsupported forms passed."
end
