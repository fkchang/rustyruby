require "open3"
require "tmpdir"
require "rbconfig"
require_relative "../lib/rustyruby/commands"
require_relative "../lib/rustyruby/repl_compiler"

ruby = RbConfig.ruby
cli = [ruby, File.expand_path("../bin/rustyrb", __dir__)]
source = <<~'SOURCE'
  p (-7).abs
  p (-7).floor
  p (-7).ceil
  p 3.clamp(-2, 2)
  p (-3).clamp(-2, 2)
  p 0.between?(-2, 2)
  p 3.between?(-2, 2)
  p 1.between?(2, 0)
  p (-2.5).abs
  p (-2.5).floor
  p (-2.5).ceil
  p 1.2.floor
  p 1.2.ceil
  p 3.5.clamp(0.5, 2.5)
  p (-3.5).clamp(-2.5, 2.5)
  p 1.5.between?(0.5, 2.5)
  p 1.5.between?(2.5, 0.5)
  p (1.0 / 0.0).clamp(0.0, 2.0)
  p [-3, 0, 4].map(&:abs)
  p [-2.5, 0.0, 2.5].map(&:floor)
  p [-2.5, 0.0, 2.5].map(&:ceil)
  p (1..3).map(&:abs)
  p [-20, 3, 20].map { |turn| turn.clamp(-10, 10) }
  def observed(label, value)
    puts label
    value
  end
  p observed("receiver", 3).clamp(observed("low", -2), observed("high", 2))
SOURCE

Dir.mktmpdir("rustyruby-numeric-") do |directory|
  path = File.join(directory, "main.rb")
  File.write(path, source)
  expected, ruby_error, ruby_status = Open3.capture3(ruby, path)
  output, error, status = Open3.capture3(*cli, "run", path)
  raise "numeric parity failed:\n#{output}\n#{error}\nCRuby:\n#{expected}\n#{ruby_error}" unless
    status.success? && ruby_status.success? && output.b == expected.b && error == ruby_error

  compiler = RustyRuby::ReplCompiler.new(File.join(directory, "session.rb"))
  compiler.commit(compiler.prepare('integer = -3'))
  compiler.commit(compiler.prepare('number = -2.5'))
  compiler.commit(compiler.prepare('values = [-3, 0, 4]'))
  %w[abs between? clamp floor ceil].each do |name|
    prefix = name.delete_suffix('?')
    raise "missing Integer #{name} completion" unless compiler.completion.candidates("integer.#{prefix}").include?("integer.#{name}")
    raise "missing Float #{name} completion" unless compiler.completion.candidates("number.#{prefix}").include?("number.#{name}")
  end
  {
    'integer.abs' => :int,
    'number.abs' => :float,
    'number.floor' => :int,
    'number.ceil' => :int,
    'integer.between?(-4, 4)' => :bool,
    'clipped = values.map(&:abs)' => [:shared, [:vec, :int]]
  }.each do |input, expected_type|
    cell = compiler.prepare(input)
    name = input.include?('=') ? :clipped : cell.result_name
    raise "wrong type for #{input}: #{cell.local_types.inspect}" unless cell.local_types[name] == expected_type
    compiler.commit(cell)
  end
  {
    'integer.abs(1)' => 'abs requires 0 arguments and no block',
    'number.floor(1)' => 'floor requires 0 arguments and no block',
    'integer.clamp(1)' => 'clamp requires 2 arguments and no block',
    'integer.clamp(1.0, 2)' => 'Expected Integer for clamp lower bound',
    'number.between?(0, 2.0)' => 'Expected Float for between? lower bound'
  }.each do |input, message|
    begin
      compiler.prepare(input)
      raise "accepted #{input}"
    rescue RustyRuby::Unsupported => problem
      raise "wrong diagnostic for #{input}: #{problem.message}" unless problem.message.include?(message)
    end
  end
  {
    'p (-9223372036854775807 - 1).abs' => 'Integer#abs outside i64 range',
    'p 1.clamp(2, 0)' => 'clamp lower bound exceeds upper bound',
    'p (1.0 / 0.0).floor' => 'Float#floor result outside i64 range',
    'p (0.0 / 0.0).ceil' => 'Float#ceil result outside i64 range',
    'p 1e30.floor' => 'Float#floor result outside i64 range',
    'p (0.0 / 0.0).between?(0.0, 1.0)' => 'Float#between? comparison undefined for NaN',
    'p (0.0 / 0.0).clamp(0.0, 1.0)' => 'Float#clamp comparison undefined for NaN'
  }.each do |input, message|
    File.write(path, "#{input}\n")
    output, error, status = Open3.capture3(*cli, "run", path)
    raise "accepted #{input}: #{output} #{error}" if status.success? || !error.include?(message)
  end
  puts "Numeric methods matched CRuby; REPL types/completion and checked failures passed."
end
