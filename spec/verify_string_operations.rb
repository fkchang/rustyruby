require "open3"
require "tmpdir"
require "rbconfig"
require_relative "../lib/rustyruby/commands"
require_relative "../lib/rustyruby/repl_compiler"

ruby = RbConfig.ruby
cli = [ruby, File.expand_path("../bin/rustyrb", __dir__)]
source = <<~'SOURCE'
  # encoding: UTF-8
  p "abcabc".sub("ab", "X")
  p "abcabc".gsub("ab", "X")
  p "abc".sub("z", "X")
  p "abc".gsub("z", "X")
  puts "[#{"é😊".sub("", "-")}]"
  puts "[#{"é😊".gsub("", "-")}]"
  p "aba".gsub("b", "<\\&|\\0|\\`|\\'>")
  p "aba".sub("b", "\\\\")
  p "aba".sub("b", "\\1\\+\\z")
  p "aba".sub("b", "\\\\k<name>")
  p "abc".sub("z", "\\k<name>")
  p "abc".center(6, "+-")
  p "abc".ljust(6, "+-")
  puts "[#{"é😊".center(6, "😊é")}]"
  puts "[#{"é😊".ljust(6, "😊é")}]"
  p "abc".center(2)
  p "abc".ljust(-2)
  p "".center(3, "+-")
  p "".ljust(3, "+-")
  original = "abc"
  p original.sub("b", "X")
  p original
  p original.gsub("", original += "!")
  p original
  def observed(label, value)
    puts label
    value
  end
  def observed_width
    puts "width"
    6
  end
  p observed("receiver", "aba").sub(observed("pattern", "b"), observed("replacement", "X"))
  p observed("receiver", "ab").center(observed_width, observed("padding", "+-"))
SOURCE

Dir.mktmpdir("rustyruby-string-ops-") do |directory|
  path = File.join(directory, "main.rb")
  File.write(path, source)
  expected, ruby_error, ruby_status = Open3.capture3(ruby, path)
  output, error, status = Open3.capture3(*cli, "run", path)
  raise "String operations parity failed:\n#{output}\n#{error}\nCRuby:\n#{expected}\n#{ruby_error}" unless
    status.success? && ruby_status.success? && output.b == expected.b && error == ruby_error

  compiler = RustyRuby::ReplCompiler.new(File.join(directory, "session.rb"))
  compiler.commit(compiler.prepare('text = "abc"'))
  compiler.commit(compiler.prepare('pattern = "b"'))
  compiler.commit(compiler.prepare('replacement = "X"'))
  %w[sub gsub center ljust].each do |name|
    raise "missing #{name} completion" unless compiler.completion.candidates("text.#{name}").include?("text.#{name}")
  end
  {
    'text.sub(pattern, replacement)' => :string,
    'text.gsub("", "-")' => :string,
    'text.center(5)' => :string,
    'text.ljust(5, "+-")' => :string
  }.each do |input, type|
    cell = compiler.prepare(input)
    raise "wrong REPL type for #{input}" unless cell.local_types[cell.result_name] == type
    compiler.commit(cell)
  end
  {
    'text.sub(/b/, "X")' => 'regular expression operations require Cargo dependencies and are unavailable in the REPL',
    'text.sub("b")' => 'requires a String pattern and String replacement',
    'text.gsub("b") { |m| m }' => 'requires a String pattern and String replacement',
    'text.gsub(1, "X")' => 'Expected String for gsub pattern',
    'text.sub("b", 1)' => 'Expected String for sub replacement',
    'text.center("5")' => 'Expected Integer for center width',
    'text.ljust(5, 1)' => 'Expected String for ljust padding',
    'text.center(5, "")' => 'zero width padding'
  }.each do |input, message|
    begin
      compiler.prepare(input)
      raise "accepted #{input}"
    rescue RustyRuby::Unsupported => problem
      raise "wrong diagnostic for #{input}: #{problem.message}" unless problem.message.include?(message)
    end
  end
  {
    'p "abc".center(4, "")' => 'zero width padding',
    'pad = ""; p "abc".ljust(1, pad)' => 'zero width padding',
    'p "abc".ljust(100000000)' => 'padding output exceeds 16 MiB safety limit',
    'p "abc".sub("b", "\\\\k<name>")' => 'named capture replacements require a regexp'
  }.each do |input, message|
    File.write(path, "#{input}\n")
    output, error, status = Open3.capture3(*cli, "run", path)
    raise "accepted #{input}: #{output}" if status.success? || !error.include?(message)
  end
  puts "String sub/gsub/center/ljust matched CRuby; REPL types, completion, and diagnostics passed."
end
