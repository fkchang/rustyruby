require "open3"
require "tmpdir"
require "rbconfig"
require_relative "../lib/rustyruby/commands"
require_relative "../lib/rustyruby/repl_compiler"

ruby = RbConfig.ruby
cli = [ruby, File.expand_path("../bin/rustyrb", __dir__)]
source = <<~'SOURCE'
  rows = [[1, 2], [3, 4]]
  p rows.flat_map { |row| row }
  p rows.collect_concat { |row| [row, row] }
  p rows.flat_map(&:length)
  p ["ab", "", "cd"].flat_map(&:chars)
  p [1, 2].flat_map { |number| [[number]] }
  p [1, 2].flat_map { |number| number * 10 }
  p [1, 2].flat_map { |number| nil }
  empty = [1, 2].select { |number| false }
  p empty.flat_map { |number| [number] }
  p empty.min_by { |number| number }
  p empty.max_by(&:abs)
  p [].min_by { |number| number }
  p [].max_by(&:abs)
  p empty.sum(7) { |number| number * 5 }
  p [].sum(0.25) { |number| number }
  p ["cat", "ox", "goat", "ib"].min_by(&:length)
  p ["first", "other", "dog"].max_by(&:length)
  p [3.0, -1.0, 2.0].min_by(&:abs)
  p [:goat, :dog, :cat].min_by { |animal| animal }
  p ["ant", "bee"].max_by { "same key" }
  seen = 0
  p [3, 2, 1].max_by { |number| seen += 1; -number }
  p seen
  p ["alpha", "beta"].sum(&:length)
  p ["alpha", "beta"].sum(0.5, &:length)
  p ["1.25", "2.5"].sum(2, &:to_f)
  p [2, 3].sum { |number| number += 2; number }

  Member = Data.define(:name, :department, :hours, :stations)
  crew = [Member.new("A", "Ops", 12, ["bridge"]), Member.new("B", "Engineering", 18, ["deck"]), Member.new("C", "Ops", 8, ["bow", "stern"])]
  p crew.group_by(&:department).transform_values { |members| members.sum(&:hours) }
  p crew.group_by { |member| member.department }.transform_values { |members| members.sum(1, &:hours) }
  p crew.flat_map(&:stations)
  p crew.max_by(&:hours)
  p [:ops, :eng, :ops].group_by { |department| department }.keys
  Shift = Struct.new(:length)
  p [Shift.new(6), Shift.new(9)].sum(&:length)

  batches = crew.each_slice(2)
  p batches.next.map(&:name)
  p batches.flat_map { |team| team.map(&:name) }
  p batches.next.map(&:name)
  p crew.each.group_by(&:department).transform_values { |members| members.sum(&:hours) }
  names = ["cat", "bird", "ox"]
  listed_names = names.each
  p listed_names.min_by(&:length)
  p listed_names.max_by(&:length)
  p listed_names.collect_concat(&:chars)
  p listed_names.sum(2, &:length)
  p [2, 3].each.sum

  def pipeline_numbers
    puts "receiver"
    [1, 2]
  end
  def pipeline_initial
    puts "initializer"
    10
  end
  p pipeline_numbers.sum(pipeline_initial) { |number| puts "visited #{number}"; number }
  live = [1]
  alias_live = live
  p live.flat_map { |number| alias_live << 2 if number == 1; [number] }
  p live.sum(if true; live = [9]; 2; else; 0; end) { |number| number }
  p live
  p alias_live

  chained = [1]
  p chained.tap { |same| same << 2 }.flat_map { |number| chained << 3 if number == 1; [number] }
  rebind = [1, 2]
  p rebind.flat_map { |number| rebind = [9]; [number] }
  p rebind

  class Report
    def initialize(label)
      @label = label
    end

    def min_by
      @label
    end
  end
  p Report.new("custom minimum").min_by
SOURCE

Dir.mktmpdir("rustyruby-pipelines-") do |directory|
  path = File.join(directory, "main.rb")
  File.write(path, source)
  expected, ruby_error, ruby_status = Open3.capture3(ruby, path)
  output, error, status = Open3.capture3(*cli, "run", path)
  unless status.success? && ruby_status.success? && output.b == expected.b && error == ruby_error
    raise "Pipeline parity failed:\n#{output}\n#{error}\nCRuby:\n#{expected}\n#{ruby_error}"
  end

  File.write(path, 'p [9223372036854775807].sum(1) { |number| number }')
  _, error, status = Open3.capture3(*cli, "run", path)
  raise "missing sum block overflow diagnostic: #{error}" if status.success? || !error.include?("integer sum outside i64 range")

  compiler = RustyRuby::ReplCompiler.new(File.join(directory, "session.rb"))
  compiler.commit(compiler.prepare('names = ["alpha", "beta"]'))
  compiler.commit(compiler.prepare('listed_names = names.each'))
  %w[flat_map collect_concat min_by max_by sum].each do |name|
    raise "missing #{name} completion" unless compiler.completion.candidates("names.#{name}").include?("names.#{name}")
    unless compiler.completion.candidates("listed_names.#{name}").include?("listed_names.#{name}")
      raise "missing Enumerator #{name} completion"
    end
  end
  {
    'characters = names.flat_map(&:chars)' => [:shared, [:vec, :string]],
    'shortest = names.min_by(&:length)' => [:option, :string],
    'longest = names.max_by(&:length)' => [:option, :string],
    'count = names.sum(&:length)' => :int,
    'listed_count = listed_names.sum(&:length)' => :int,
    'listed_characters = listed_names.collect_concat(&:chars)' => [:shared, [:vec, :string]]
  }.each do |input, type|
    name = input.split('=').first.strip.to_sym
    cell = compiler.prepare(input)
    raise "wrong REPL type for #{input}: #{cell.local_types.inspect}" unless cell.local_types[name] == type
    compiler.commit(cell)
  end
  {
    'names.flat_map' => 'requires a block',
    'names.collect_concat { |name| [] }' => 'cannot infer collect_concat block Array element type',
    'names.flat_map { |name| next [name] }' => 'next in a flat_map block is unsupported',
    'names.max_by(2, &:length)' => 'takes no arguments',
    'names.min_by(&:empty?)' => 'min_by key must be an Integer, Float, String, or Symbol',
    'names.sum(1, 2, &:length)' => 'zero or one numeric initializer',
    'names.sum("seed", &:length)' => 'initializer must be Integer or Float',
    'names.sum { |name| name }' => 'sum block must return Integer or Float',
    'names.group_by(&:empty?)' => 'expected String, Symbol, or Integer group key',
    'names.each_with_index.flat_map { |name| [name] }' => 'requires an Enumerator yielding one value at a time',
    'listed_names.sum' => 'requires an Enumerator yielding Integer or Float without a block'
  }.each do |input, message|
    begin
      compiler.prepare(input)
      raise "accepted #{input}"
    rescue RustyRuby::Unsupported => problem
      raise "wrong diagnostic for #{input}: #{problem.message}" unless problem.message.include?(message)
    end
  end
  puts "Array and Enumerator pipelines matched CRuby and passed REPL type, completion, and diagnostic checks."

  if (engine = ENV['RUSTYRUBY_EVCXR'])
    input = <<~'INPUT'
      Member = Data.define(:department, :hours)
      crew = [Member.new("Ops", 12), Member.new("Eng", 18), Member.new("Ops", 8)]
      crew.group_by(&:department).transform_values { |members| members.sum(&:hours) }
      crew.max_by(&:hours)&.department
      crew.collect_concat { |member| [member.hours, member.hours + 1] }
      batches = crew.each_slice(2)
      batches.flat_map { |team| team.map(&:hours) }
      crew.min_by(&:missing)
      crew.sum(3, &:hours)
      \quit
    INPUT
    expected = <<~OUTPUT
      => :Member
      => [#<data Member department="Ops", hours=12>, #<data Member department="Eng", hours=18>, #<data Member department="Ops", hours=8>]
      => {"Ops" => 20, "Eng" => 18}
      => "Eng"
      => [12, 13, 18, 19, 8, 9]
      => #<Enumerator>
      => [12, 18, 8]
      => 41
    OUTPUT
    output, error, status = Open3.capture3(*cli, 'repl', '--evcxr', engine, stdin_data: input)
    unless status.success? && output == expected && error.include?('&:method missing is not supported for Member') && !error.include?('Native evaluation failed')
      raise "Live pipelines failed:\n#{output}\n#{error}"
    end
    puts "Live pipelines passed with persistent records and Enumerators, grouping, flattening, and diagnostic recovery."
  end
end
