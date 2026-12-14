require "open3"
require "tmpdir"
require "rbconfig"
require_relative "../lib/rustyruby/commands"
require_relative "../lib/rustyruby/repl_compiler"

ruby = RbConfig.ruby
cli = [ruby, File.expand_path("../bin/rustyrb", __dir__)]
source = <<~'SOURCE'
  Agent = Struct.new(:name, :role)
  agent = Agent.new("Rusty", "Driver")
  puts "#{agent.name} is the #{agent.role}"
  p agent
  p Agent.new("Linus", "Scout").name
  Badge = Data.define(:label, :level)
  badge = Badge.new("Gold", 3)
  p badge.label
  p badge
SOURCE

Dir.mktmpdir("rustyruby-struct-") do |directory|
  path = File.join(directory, "main.rb")
  File.write(path, source)
  expected, ruby_error, ruby_status = Open3.capture3(ruby, path)
  output, error, status = Open3.capture3(*cli, "run", path)
  raise "Struct/Data parity failed:\n#{output}\n#{error}\nCRuby:\n#{expected}\n#{ruby_error}" unless
    status.success? && ruby_status.success? && output.b == expected.b && error == ruby_error

  compiler = RustyRuby::ReplCompiler.new(File.join(directory, "session.rb"))
  declaration = compiler.prepare('Agent = Struct.new(:name, :role)')
  raise "record definition emitted before type inference" if declaration.items.any? { |item| item.include?("struct R_Agent") }
  compiler.commit(declaration)
  constructor = compiler.prepare('agent = Agent.new("Rusty", "Driver")')
  raise "missing record type" unless constructor.local_types[:agent] == :Agent
  raise "record definition not emitted" unless constructor.items.any? { |item| item.include?("struct R_Agent") }
  compiler.commit(constructor)
  raise "record completion missing" unless compiler.completion.candidates("agent.na") == ["agent.name"]
  compiler.commit(compiler.prepare('agent.name'))
  {
    'Agent.new("Only")' => 'wrong record constructor arguments',
    'Agent.new("A", "B", "C")' => 'wrong record constructor arguments',
    'agent.name = "New"' => 'record fields are read-only',
    'Agent.new("A", 2)' => 'inconsistent record field types'
  }.each do |input, message|
    begin
      compiler.prepare(input)
      raise "accepted #{input}"
    rescue RustyRuby::Unsupported => problem
      raise "wrong diagnostic for #{input}: #{problem.message}" unless problem.message.include?(message)
    end
  end
  {
    'Agent = Struct.new()' => 'Struct.new requires at least one field symbol',
    'Agent = Struct.new("name")' => 'expected a simple field symbol',
    'Agent = Struct.new(:name, :name)' => 'duplicate record or field',
    'Agent = Struct.new(:name, keyword_init: true)' => 'expected a simple field symbol'
  }.each do |input, message|
    File.write(path, "#{input}\n")
    output, error, status = Open3.capture3(*cli, "run", path)
    raise "accepted #{input}: #{output}" if status.success? || !error.include?(message)
  end
  puts "Struct and Data records matched CRuby; REPL inference, completion, and rejection passed."
end
