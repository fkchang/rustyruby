require "open3"
require "tmpdir"
require "rbconfig"

cli = [RbConfig.ruby, File.expand_path("../bin/rustyrb", __dir__)]
source = <<~'SOURCE'
  def observed(value)
    puts "observed: #{value}"
    value
  end
  stats = {alice: {wins: 3, losses: 1}}
  stats.each {|k, v| puts "key: #{k} val: #{v}"}
  numbers = {one: 1, two: 2}
  numbers.each {|k, v| puts "key: #{k} val: #{v}"}
  puts "symbol=#{:alice}; nil=#{nil}; array=#{[1, 2]}"
  strings = {name: "Alice"}
  puts "present=#{strings[:name]}; missing=#{strings[:missing]}"
  puts "#{observed("first")} #{observed("second")}"
  puts "range=#{(1..3)}"
SOURCE
expected = <<~'OUTPUT'
  key: alice val: {:wins => 3, :losses => 1}
  key: one val: 1
  key: two val: 2
  symbol=alice; nil=; array=[1, 2]
  present=Alice; missing=
  observed: first
  observed: second
  first second
  range=1..3
OUTPUT
Dir.mktmpdir("rustyruby-interpolation-") do |directory|
  path = File.join(directory, "main.rb")
  File.write(path, source)
  out, err, status = Open3.capture3(*cli, "run", path)
  raise "native interpolation failed:\n#{out}\n#{err}" unless status.success? && out == expected && err.empty?
  ruby_out, ruby_err, ruby_status = Open3.capture3(RbConfig.ruby, path)
  # Our existing inspect formatter uses hash rockets; Ruby 3.4 uses symbol labels.
  ruby_expected = expected.sub('{:wins => 3, :losses => 1}', '{wins: 3, losses: 1}')
  raise "CRuby behavior changed: #{ruby_out}\n#{ruby_err}" unless ruby_status.success? && ruby_out == ruby_expected && ruby_err.empty?
  File.write(path, 'puts "symbol=#{:a}; nil=#{nil}; values=#{[1, 2]}"')
  out, err, status = Open3.capture3(*cli, "run", path)
  raise "standalone interpolation failed: #{out}\n#{err}" unless status.success? && out == "symbol=a; nil=; values=[1, 2]\n" && err.empty?
end
puts "Interpolation: nested hash each, symbol keys, nil, arrays, optional values, and exactly-once evaluation passed."

if (engine = ENV["RUSTYRUBY_EVCXR"])
  input = <<~'SOURCE'
    stats = {alice: {wins: 3}}
    stats.each {|k, v| puts "key: #{k} val: #{v}"}
    _
    \quit
  SOURCE
  out, err, status = Open3.capture3(*cli, "repl", "--evcxr", engine, stdin_data: input)
  expected = "=> {:alice => {:wins => 3}}\nkey: alice val: {:wins => 3}\n=> {:alice => {:wins => 3}}\n=> {:alice => {:wins => 3}}\n"
  raise "live interpolation failed:\n#{out}\n#{err}" unless status.success? && out == expected && !err.match?(/Native evaluation failed|Runtime error:/)
  puts "Live REPL: user's each/interpolation expression and retained result passed."
end
