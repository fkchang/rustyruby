require "open3"
require "tmpdir"
require "rbconfig"
require_relative "../lib/rustyruby/commands"
require_relative "../lib/rustyruby/repl_compiler"

ruby = RbConfig.ruby
cli = [ruby, File.expand_path("../bin/rustyrb", __dir__)]
source = <<~'SOURCE'
  values = [1, 2, 3, 4]
  rng = Random.new(42)
  first = values.sample(2, random: rng)
  second = values.shuffle(random: rng)
  draw = rng.rand(6)
  replay = Random.new(42)
  p first
  p values.sample(2, random: replay)
  p second
  p values.shuffle(random: replay)
  p draw == replay.rand(6)
  p first.sort.uniq.length
  p second.sort
  p values
  shared = Random.new(7)
  alias_rng = shared
  a = shared.rand(100)
  b = alias_rng.rand(100)
  control = Random.new(7)
  p a == control.rand(100)
  p b == control.rand(100)
  zero = Random.new(11)
  p values.sample(0, random: zero)
  after = zero.rand(100)
  untouched = Random.new(11)
  p after == untouched.rand(100)
  p rng.rand(1)
  p values.sample(20).sort
  p values.sample(1).length
  p values.sample.nil?
  empty = values.select { |n| n < 0 }
  p empty.sample
  p empty.sample(2)
  p empty.shuffle
SOURCE

Dir.mktmpdir("rustyruby-random-") do |directory|
  path = File.join(directory, "main.rb")
  File.write(path, source)
  first_out, first_err, first_status = Open3.capture3(*cli, "run", path)
  second_out, second_err, second_status = Open3.capture3(*cli, "run", path)
  raise "seeded random changed between runs: #{first_out}\n#{first_err}\n#{second_out}\n#{second_err}" unless
    first_status.success? && second_status.success? && first_out == second_out && first_err.empty? && second_err.empty?
  lines = first_out.lines.map(&:strip)
  raise "random invariants failed: #{first_out}" unless lines[0] == lines[1] && lines[2] == lines[3] &&
    lines[4] == 'true' && lines[5] == '2' && lines[6] == '[1, 2, 3, 4]' && lines[7] == '[1, 2, 3, 4]' &&
    lines[8, 2] == %w[true true] && lines[10] == '[]' && lines[11] == 'true' &&
    lines[12] == '0' && lines[13] == '[1, 2, 3, 4]' && lines[14] == '1' &&
    lines[15] == 'false' && lines[16] == 'nil' && lines[17] == '[]' && lines[18] == '[]'

  File.write(path, "puts rand(6)\nputs rand\nputs [1, 2].sample\nrng = Random.new\nputs rng.rand\nputs [1, 2].sample(random: rng)\n")
  output, error, status = Open3.capture3(*cli, "run", path)
  values = output.lines.map(&:strip)
  raise "bare random bounds failed: #{output} #{error}" unless status.success? && error.empty? &&
    values.size == 5 && (0...6).cover?(Integer(values[0])) && (0.0...1.0).cover?(Float(values[1])) &&
    [1, 2].include?(Integer(values[2])) && (0.0...1.0).cover?(Float(values[3])) && [1, 2].include?(Integer(values[4]))

  compiler = RustyRuby::ReplCompiler.new(File.join(directory, "session.rb"))
  compiler.commit(compiler.prepare('values = [1, 2]'))
  raise "unsupported random completion offered" unless compiler.completion.candidates('ran').empty? && compiler.completion.candidates('values.sam').empty?
  ['Random.new(1)', 'rand(6)', 'values.sample', 'values.shuffle'].each do |input|
    begin
      compiler.prepare(input)
      raise "accepted REPL random #{input}"
    rescue RustyRuby::Unsupported => problem
      raise "wrong REPL diagnostic: #{problem.message}" unless problem.message.include?('random operations require Cargo dependencies')
    end
  end
  {
    'p Random.new("seed")' => 'Expected Integer for Random seed',
    'p rand(0)' => 'rand bound must be positive',
    'p rand(-2)' => 'rand bound must be positive',
    'p rand(1..3)' => 'Expected Integer for rand bound',
    'p [1, 2].sample(-1)' => 'sample count cannot be negative',
    'p [1, 2].sample(1, random: 2)' => 'Expected Random for random: option',
    'p [1, 2].shuffle(1)' => 'shuffle accepts no positional arguments'
  }.each do |input, message|
    File.write(path, "#{input}\n")
    output, error, status = Open3.capture3(*cli, "run", path)
    raise "accepted #{input}: #{output} #{error}" if status.success? || !error.include?(message)
  end
  puts "Seeded Random and Array draws passed deterministic and bounds checks; REPL rejected Cargo-backed calls."
end
