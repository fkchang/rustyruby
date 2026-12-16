require "open3"
require "rbconfig"
require "tmpdir"
require_relative "../lib/rustyruby/commands"
require_relative "../lib/rustyruby/repl_compiler"

ruby = RbConfig.ruby
cli = [ruby, File.expand_path("../bin/rustyrb", __dir__)]
strings = <<~'RUBY'
  p "  Ada\tMatz  ".split
  p "  Ada\tMatz  ".split()
  p " a\v  b\f  c\r\n".split(nil)
  puts " a b c ".split(" ").join("|")
  puts " a\0b ".split.join("|")
  p " a\t  b  ".split(" ", 1)
  p " a\t  b  ".split(" ", 2)
  p " a\t  b  ".split(" ", 3)
  p " a\t  b  ".split(nil, -1)
  p " \t\n".split(nil, -2)
  p " \t\n".split(nil, 2)
  p "".split
  p "".split(nil, 1)
  p "".split("::", -1)
  separator = "::"
  limit = 2
  p "::a::::".split(separator)
  p "::a::::".split(separator, 0)
  p "::a::::".split(separator, -1)
  p "::a::::".split(separator, limit)
  p "::a::::".split(separator, 3)
  p "aaa".split("aa", -1)
  p "start😊mid😊".split("😊", -1)
  puts "é😊é".split("").join("|")
  puts "é😊é".split("", 2).join("|")
  p "é😊".split("", 2)
  p "é😊".split("", 3)
  p "é😊".split("", -1)
  p "".split("", -1)
  separators = ["::", "", " "]
  p "a::b".split(separators[0])
  p "é😊".split(separators[1])
  p "a  b".split(separators[2])
  p "a  b".split(separators[3])
  text = "a::b::"
  p text.split((text += "!"), -1)
  p text
  def observed(label, value)
    puts label
    value
  end
  def observed_limit
    puts "limit"
    2
  end
  p observed("receiver", "a::b").split(observed("separator", "::"), observed_limit)
RUBY
regexes = <<~'RUBY'
  p "alpha, beta; gamma".split(/[,;] +/)
  p " a  b ".split(/ /)
  p " a  b ".split(/\s+/, -1)
  p "AxxBXX".split((/xx/i), -1)
  p "a,,b".split(/,/)
  p "::a::::".split(/(::)/, 2)
  p "a/::b/".split(/(:*)\//, -1)
  p "a,b:c".split(/(,)|(:)/)
  p "a,b:".split(/(,)|(:)/, 0)
  p "é😊".split(//, -1)
  p "é😊".split(//, 2)
  p "é😊".split(/()/, -1)
  p "ab".split(/a*/, -1)
  p "cabadd".split(/a*/, 3)
  p "a\nb\n".split(/^/, -1)
  p "a\nb\n".split(/$/, -1)
  p "whole".split(/(whole)/, 1)
  p "".split(/()/, -1)
RUBY

Dir.mktmpdir("rustyruby-split-") do |directory|
  path = File.join(directory, "main.rb")
  {strings => false, regexes => true}.each do |source, needs_regex|
    File.write(path, source)
    dependencies = RustyRuby::Commands.program(path).dependencies
    raise "wrong split Cargo dependencies: #{dependencies.inspect}" unless dependencies.key?("regex") == needs_regex
    expected, ruby_error, ruby_status = Open3.capture3(ruby, path)
    output, error, status = Open3.capture3(*cli, "run", path)
    unless status.success? && ruby_status.success? && output.b == expected.b && error == ruby_error
      raise "String#split parity failed:\n#{output}\n#{error}\nCRuby:\n#{expected}\n#{ruby_error}"
    end
  end

  compiler = RustyRuby::ReplCompiler.new(File.join(directory, "session.rb"))
  compiler.commit(compiler.prepare('text = "a::b"'))
  compiler.commit(compiler.prepare('separator = "::"'))
  raise "missing split completion" unless compiler.completion.candidates("text.spl").include?("text.split")
  ["text.split", "text.split()", "text.split(nil)", "text.split(separator, -1)"].each do |input|
    cell = compiler.prepare(input)
    raise "wrong REPL result type for #{input}" unless cell.local_types[cell.result_name] == [:shared, [:vec, :string]]
    compiler.commit(cell)
  end
  {
    'text.split(/::/)' => "regular expression operations require Cargo dependencies and are unavailable in the REPL",
    'text.split { |item| item }' => "accepts up to two arguments and no block",
    'text.split(":", 2, 3)' => "accepts up to two arguments and no block",
    'text.split(1)' => "split separator must be a String, nil, or regular expression literal",
    'text.split(":", "2")' => "Expected Integer for split limit"
  }.each do |input, message|
    begin
      compiler.prepare(input)
      raise "accepted #{input}"
    rescue RustyRuby::Unsupported => problem
      raise "wrong diagnostic for #{input}: #{problem.message}" unless problem.message.include?(message)
    end
  end

  File.write(path, 'p "a:b".split(/(?=b)/)')
  begin
    RustyRuby::Commands.program(path)
    raise "accepted lookahead in a split separator"
  rescue RustyRuby::Unsupported => problem
    raise "wrong regex diagnostic: #{problem.message}" unless problem.message.include?("lookaround is not supported")
  end

  File.write(path, 'p "".split(nil, 2147483648)')
  _, error, status = Open3.capture3(*cli, "run", path)
  raise "accepted an out-of-range limit: #{error}" if status.success? || !error.include?("limit outside signed 32-bit range")

  puts "String#split matched CRuby for String and regex separators; REPL types, completion, and diagnostics passed."
end
