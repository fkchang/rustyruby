require "open3"
require "tmpdir"
require "rbconfig"
require_relative "../lib/rustyruby/commands"

ruby = "/Users/fkchang/.rvm/wrappers/ruby-3.4.10/ruby"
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

  [
    ['Set.new([1])', "requires require 'set'"],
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
