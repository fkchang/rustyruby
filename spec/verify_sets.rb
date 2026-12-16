require "open3"
require "tmpdir"
require "rbconfig"
require_relative "../lib/rustyruby/commands"
require_relative "../lib/rustyruby/repl_compiler"

ruby = RbConfig.ruby
cli = [ruby, File.expand_path("../bin/rustyrb", __dir__)]
source = <<~'SOURCE'
  require "set"
  first = Set.new([3, 1, 3, 2])
  same = first
  first.add(4)
  same << 5
  puts first.to_a.join(",")
  puts same.include?(3)
  puts first.size
  puts first.length
  puts first.empty?
  first.delete(3)
  puts same.to_a.join(",")
  second = [5, 2, 6, 2].to_set
  puts first.union(second).to_a.join(",")
  puts first.intersection(second).to_a.join(",")
  puts first.difference(second).to_a.join(",")
  puts (first | second).to_a.join(",")
  puts (first & second).to_a.join(",")
  puts (first - second).to_a.join(",")
  p first
SOURCE
Dir.mktmpdir("rustyruby-sets-") do |directory|
  path = File.join(directory, "sets.rb")
  File.write(path, source)
  expected, expected_err, ruby_status = Open3.capture3(ruby, path)
  actual, actual_err, rust_status = Open3.capture3(*cli, "run", path)
  raise "Set parity failed:\n#{actual}\n#{actual_err}\nexpected:\n#{expected}\n#{expected_err}" unless ruby_status.success? && rust_status.success? && actual == expected && actual_err.empty?

  implicit = <<~'SOURCE'
    a = Set.new([1, 2, 1])
    b = [2, 3, 2].to_set
    puts a.to_a.join(",")
    puts b.to_a.join(",")
  SOURCE
  File.write(path, implicit)
  implicit_expected, implicit_ruby_err, implicit_ruby_status = Open3.capture3(ruby, path)
  implicit_actual, implicit_rust_err, implicit_rust_status = Open3.capture3(*cli, "run", path)
  raise "implicit Set parity failed: #{implicit_actual} #{implicit_rust_err}" unless implicit_ruby_status.success? && implicit_rust_status.success? && implicit_actual == implicit_expected && implicit_rust_err.empty?

  repl = RustyRuby::ReplCompiler.new(File.join(directory, "session.rb"))
  first = repl.prepare("Set.new([1, 2])")
  raise "REPL omitted Set runtime" unless first.rust.include?("struct R2rSet")
  repl.commit(first)
  second = repl.prepare("a = [1, 2].to_set")
  repl.commit(second)
  raise "missing Set completion" unless repl.completion.candidates("Set.") == ["Set.new"]
  raise "missing typed Set completion" unless repl.completion.candidates("a.to") == ["a.to_a"]
  third = repl.prepare("a.add(3)")
  raise "REPL omitted Set mutation" unless third.rust.include?(".add(")
  array_cell = repl.prepare("numbers = [1, 2]")
  repl.commit(array_cell)
  raise "missing Array#to_set completion" unless repl.completion.candidates("numbers.to") == ["numbers.to_enum", "numbers.to_set"]

  [
    ['require "set"; Set.new([])', 'expects an Array of Integer'],
    ['require "set"; Set.new([1, "x"])', 'array element'],
    ['require "set"; a = Set.new([1]); a.add("x")', 'set element'],
    ['require "set"; a = Set.new([1]); a.union(Set.new(["x"]))', 'set operand']
  ].each do |input, fragment|
    begin
      File.write(path, input)
      RustyRuby::Application.new(path).compile
      raise "accepted unsupported Set form: #{input}"
    rescue RustyRuby::Unsupported => error
      raise "wrong Set diagnostic: #{error.message}" unless error.message.include?(fragment)
    end
  end
end
puts "Typed Sets: Ruby parity for order, aliases, mutation, algebra, and display; unsupported types rejected."
