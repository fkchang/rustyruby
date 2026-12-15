require "open3"
require "tmpdir"
require "rbconfig"
require_relative "../lib/rustyruby/commands"
require_relative "../lib/rustyruby/repl_compiler"

ruby = RbConfig.ruby
cli = [ruby, File.expand_path("../bin/rustyrb", __dir__)]
source = <<~'SOURCE'
  inner = {"name" => "Rusty"}
  outer = {agent: inner}
  p outer.dig(:agent, "name")
  p outer.dig(:agent, "missing")
  p outer.dig(:missing, "name")
  p outer.dig(:agent)
  counts = {team: {score: 0}}
  p counts.dig(:team, :score)
  p counts.dig(:missing, :score)
  flags = {team: {active: false}}
  p flags.dig(:team, :active)
  defaults = Hash.new(9)
  defaults[:present] = 0
  p defaults.dig(:present)
  p defaults.dig(:missing)
  inner_default = Hash.new(8)
  inner_default["present"] = 0
  nested_defaults = {team: inner_default}
  p nested_defaults.dig(:team, "missing")
  p nested_defaults.dig(:missing, "present")
  def first_key
    puts "first"
    :missing
  end
  def second_key
    puts "second"
    "name"
  end
  p outer.dig(first_key, second_key)
  def make_outer
    puts "receiver"
    {agent: {"name" => "Rusty"}}
  end
  p make_outer.dig(first_key, second_key)
SOURCE

Dir.mktmpdir("rustyruby-dig-") do |directory|
  path = File.join(directory, "main.rb")
  File.write(path, source)
  expected, ruby_error, ruby_status = Open3.capture3(ruby, path)
  output, error, status = Open3.capture3(*cli, "run", path)
  raise "Hash#dig parity failed:\n#{output}\n#{error}\nCRuby:\n#{expected}\n#{ruby_error}" unless
    status.success? && ruby_status.success? && output.b == expected.b && error == ruby_error

  compiler = RustyRuby::ReplCompiler.new(File.join(directory, "session.rb"))
  compiler.commit(compiler.prepare('inner = {"name" => "Rusty"}'))
  compiler.commit(compiler.prepare('outer = {agent: inner}'))
  found = compiler.prepare('found = outer.dig(:agent, "name")')
  raise "wrong dig type: #{found.local_types.inspect}" unless found.local_types[:found] == [:option, :string]
  compiler.commit(found)
  nested = compiler.prepare('maybe_inner = outer.dig(:agent)')
  raise "wrong nested type: #{nested.local_types.inspect}" unless nested.local_types[:maybe_inner] == [:option, [:hash, :string, :string, false]]
  compiler.commit(nested)
  completion = compiler.completion
  raise "dig completion missing" unless completion.candidates('outer.di') == ['outer.dig']
  raise "safe String completion missing" unless completion.candidates('found&.up') == ['found&.upcase'] && completion.candidates('up', 'found&.') == ['upcase']
  raise "unsafe optional completion offered" unless completion.candidates('found.up').empty?
  raise "safe Hash completion missing" unless completion.candidates('maybe_inner&.di') == ['maybe_inner&.dig'] && completion.candidates('di', 'maybe_inner&.') == ['dig']
  raise "unsafe optional Hash completion offered" unless completion.candidates('maybe_inner.di').empty?
  {
    'outer.dig' => 'dig requires one or more keys',
    'outer.dig(:agent, :name)' => 'Expected String for dig key 2',
    'outer.dig(:agent, "name", :extra)' => 'dig cannot continue through String',
    'outer.dig(:agent) { 1 }' => 'dig requires one or more keys and no block'
  }.each do |input, message|
    begin
      compiler.prepare(input)
      raise "accepted #{input}"
    rescue RustyRuby::Unsupported => problem
      raise "wrong diagnostic for #{input}: #{problem.message}" unless problem.message.include?(message)
    end
  end
  puts "Hash#dig matched CRuby; REPL types, guarded completion, and path diagnostics passed."
end
