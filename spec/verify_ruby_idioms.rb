require "open3"
require "rbconfig"
require "tmpdir"
require_relative "../lib/rustyruby/commands"
require_relative "../lib/rustyruby/repl_compiler"

root = File.expand_path("..", __dir__)
cli = [RbConfig.ruby, File.join(root, "bin/rustyrb")]
source = <<~'SOURCE'
  def labelled(value)
    puts value
    value
  end
  def divisible_by_3(i)
    i % 3 == 0 ? true : false
  end
  a = "hello"
  b = "世界"
  puts a + b
  puts a
  puts b
  puts labelled("left") + labelled("right")
  puts divisible_by_3(12)
  puts divisible_by_3(13)
  puts -5 % 3
  puts 5 % -3
  puts -5 % -3
  puts -9223372036854775808 % -1
  puts 9223372036854775807 % -9223372036854775808
  (0..10).each { |i| puts i }
  (0...10).each { |i| puts i }
  (3..1).each { |i| puts "unexpected" }
  (3...3).each { |i| puts "unexpected" }
  (-2..0).each { |i| puts i }
  (9223372036854775807..9223372036854775807).each { |i| puts i }
  limit = 2
  range = (0..limit)
  range.each { |i| limit += 1 }
  range.each { |i| puts i }
  puts limit
SOURCE
Dir.mktmpdir("rustyruby-idioms-") do |directory|
  path = File.join(directory, "idioms.rb")
  compiler = RustyRuby::ReplCompiler.new(File.join(directory, "session.rb"))
  {
    "(..3)" => "both integer endpoints",
    "(1..)" => "both integer endpoints",
    "(1.0..3)" => "integer endpoints",
    "2.0 % 3" => "modulo requires Integer operands",
    '"a" + 1' => "incompatible operands"
  }.each do |input, diagnostic|
    begin
      compiler.prepare(input + "\n")
      raise "accepted unsupported input: #{input}"
    rescue RustyRuby::Unsupported => error
      raise "wrong rejection for #{input}: #{error.message}" unless error.message.include?(diagnostic)
    end
  end
  File.write(path, source)
  ruby_out, ruby_err, ruby_status = Open3.capture3(RbConfig.ruby, path)
  out, err, status = Open3.capture3(*cli, "run", path)
  raise "CRuby comparison failed:\n#{out}\n#{err}" unless ruby_status.success? && status.success? && out == ruby_out && err == ruby_err
  # Also exercise compiler selection for a program with no helpers/classes/loops.
  File.write(path, 'puts "a" + "b"; puts -5 % 3')
  out, err, status = Open3.capture3(*cli, "run", path)
  raise "standalone operators failed: #{out}\n#{err}" unless status.success? && out == "ab\n1\n"
end
puts "CRuby parity: string concatenation/order, signed modulo boundaries, inclusive/exclusive and reusable integer ranges passed."

if (engine = ENV["RUSTYRUBY_EVCXR"])
  input = <<~'SOURCE'
    "hello " + "world"
    -5 % 3
    span = (0..2)
    span.each { |i| puts i }
    span.each { |i| puts i }
    (0...2).each { |i| puts i }
    _
    (3..1).each { |i| puts i }
    (1.0..3).each { |i| puts i }
    _
    1 % 0
    _
    \quit
  SOURCE
  expected = "=> \"hello world\"\n=> 1\n=> 0..2\n0\n1\n2\n=> 0..2\n0\n1\n2\n=> 0..2\n0\n1\n=> 0...2\n=> 0...2\n=> 3..1\n=> 3..1\n=> nil\n"
  out, err, status = Open3.capture3(*cli, "repl", "--evcxr", engine, stdin_data: input)
  raise "REPL failed:\n#{out}\n#{err}" unless status.success? && out == expected && err.include?("ranges require integer endpoints") && err.include?("integer modulo by zero") && err.include?("Session reset")
  puts "Live REPL: string +, modulo, reusable range values, each results, rejection recovery, and zero-divisor reset passed."
end
