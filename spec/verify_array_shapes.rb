require "open3"
require "tmpdir"
require "rbconfig"
require_relative "../lib/rustyruby/commands"
require_relative "../lib/rustyruby/repl_compiler"

ruby = RbConfig.ruby
cli = [ruby, File.expand_path("../bin/rustyrb", __dir__)]
source = <<~'SOURCE'
  vaults = [7, 12, 21]
  crew = ["Rusty", "Linus"]
  p vaults.zip(crew)
  vaults.zip(crew).each { |number, name| puts "#{number}:#{name}" }
  p vaults.zip(["A", "B", "C", "extra"])
  empty_crew = crew.select { |name| name.empty? }
  p vaults.zip(empty_crew)
  empty_vaults = vaults.select { |number| number < 0 }
  p empty_vaults.zip(crew)
  p vaults
  p crew
  nested = [[[1], [2]], [[3]]]
  p nested.flatten
  p nested.flatten(0)
  p nested.flatten(1)
  p nested.flatten(2)
  p nested.flatten(-1)
  p nested.flatten(1000000)
  p nested
  p vaults.flatten
SOURCE

Dir.mktmpdir("rustyruby-array-shapes-") do |directory|
  path = File.join(directory, "main.rb")
  File.write(path, source)
  expected, ruby_error, ruby_status = Open3.capture3(ruby, path)
  output, error, status = Open3.capture3(*cli, "run", path)
  raise "Array shape parity failed:\n#{output}\n#{error}\nCRuby:\n#{expected}\n#{ruby_error}" unless
    status.success? && ruby_status.success? && output.b == expected.b && error == ruby_error

  compiler = RustyRuby::ReplCompiler.new(File.join(directory, "session.rb"))
  compiler.commit(compiler.prepare('vaults = [7, 12, 21]'))
  compiler.commit(compiler.prepare('crew = ["Rusty", "Linus"]'))
  compiler.commit(compiler.prepare('nested = [[[1], [2]], [[3]]]'))
  pairs = compiler.prepare('pairs = vaults.zip(crew)')
  expected_pairs = [:shared, [:vec, [:pair, :int, [:option, :string]]]]
  raise "wrong zip type: #{pairs.local_types.inspect}" unless pairs.local_types[:pairs] == expected_pairs
  compiler.commit(pairs)
  compiler.commit(compiler.prepare('pairs.flatten(0)'))
  flat = compiler.prepare('flat = nested.flatten(1)')
  raise "wrong flatten type: #{flat.local_types.inspect}" unless flat.local_types[:flat] == [:shared, [:vec, [:vec, :int]]]
  compiler.commit(flat)
  %w[flatten zip].each do |name|
    raise "missing #{name} completion" unless compiler.completion.candidates("vaults.#{name}").include?("vaults.#{name}")
  end
  {
    'vaults.flatten(1.5)' => 'flatten depth must be a literal Integer',
    'vaults.flatten(1, 2)' => 'flatten accepts zero or one literal Integer depth',
    'vaults.flatten { |x| x }' => 'flatten accepts zero or one literal Integer depth',
    'vaults.zip' => 'zip requires exactly one typed Array argument',
    'vaults.zip(1)' => 'zip argument must be a fully typed Array',
    'vaults.zip(crew, crew)' => 'zip requires exactly one typed Array argument',
    'vaults.zip(crew) { |a,b| p a }' => 'zip requires exactly one typed Array argument',
    'vaults.zip([])' => 'zip argument must be a fully typed Array',
    'vaults.zip([[]])' => 'zip argument must be a fully typed Array',
    'pairs.flatten' => 'flatten cannot descend into heterogeneous pairs',
    'pairs.flatten(1)' => 'flatten cannot descend into heterogeneous pairs'
  }.each do |input, message|
    begin
      compiler.prepare(input)
      raise "accepted #{input}"
    rescue RustyRuby::Unsupported => problem
      raise "wrong diagnostic for #{input}: #{problem.message}" unless problem.message.include?(message)
    end
  end
  puts "Array flatten/zip matched CRuby; REPL types, completion, and diagnostics passed."
end
