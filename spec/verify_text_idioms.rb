require "open3"
require "tmpdir"
require "rbconfig"
require_relative "../lib/rustyruby/commands"
require_relative "../lib/rustyruby/repl_compiler"

cli = [RbConfig.ruby, File.expand_path("../bin/rustyrb", __dir__)]
source = <<~'SOURCE'
  # encoding: UTF-8
  names = [" alice ", "BOB", " carol "]
  clean = names.map { |name| name.strip.downcase }
  selected = clean.select { |name| name.include?("a") }
  message = "Selected: "
  old_message = message
  message += selected.join(", ")
  puts message
  puts old_message
  puts names.join("|")
  def decorate(text)
    text += "!"
    text
  end
  original = "hello"
  puts decorate(original)
  puts original
  puts names.map { |name| name += "!" }.join("|")
  names.each do |name|
    name += "?"
    puts name
  end
  puts names.join
  {a: "hello"}.each do |key, value|
    value += "!"
    puts value
  end
  text = "a"
  result = text += (text += "b")
  puts result
  puts text
  puts text.include?(text += "x")
  puts text
  values = ["a", "b"]
  puts values.join(if true; values << "c"; ","; else; "|"; end)
  puts values.join(if true; values = ["new"]; "/"; else; "|"; end)
  puts values.join
  puts [].join(",")
  empty = []; puts empty.join
  typed_empty = ["seed"]; typed_empty = []; puts typed_empty.join("—")
  puts [""].join("x")
  puts ["a", "b"].join("—")
  puts "".include?("")
  puts "abc".include?("")
  puts "abc".include?("d")
  puts "🦀 café".include?("café")
  ["straße", "İ", "ΟΣ", "ΣΣ", "ﬃ", "élève", ""].each do |word|
    puts word.upcase
    puts word.downcase
  end
  ["\0\t\n\v\f\r x \0", " \t\0", "\u00a0x\u00a0", "\u2003x\u2003", "a\0b", ""].each do |word|
    puts "[#{word.strip}]"
  end
  def observed(label)
    puts "observed: #{label}"
    label
  end
  puts observed("text").upcase
  puts observed("receiver").include?(observed("needle"))
  def list
    puts "list"
    ["a", "b"]
  end
  puts list.join(observed("separator"))
  suffix = "end"
  suffix += observed("once")
  puts suffix
SOURCE
Dir.mktmpdir("rustyruby-text-") do |directory|
  path = File.join(directory, "main.rb")
  File.write(path, source)
  expected, ruby_error, ruby_status = Open3.capture3(RbConfig.ruby, path)
  out, err, status = Open3.capture3(*cli, "run", path)
  raise "text parity failed:\n#{out}\n#{err}\nCRuby:\n#{expected}\n#{ruby_error}" unless status.success? && ruby_status.success? && out.b == expected.b && err == ruby_error
  puts "Text idioms matched CRuby: complete chain, Unicode casing, Ruby strip rules, join empties, aliases, helpers/blocks, nested +=, and evaluation order."

  compiler = RustyRuby::ReplCompiler.new(File.join(directory, "session.rb"))
  compiler.commit(compiler.prepare('text = "hello"'))
  compiler.commit(compiler.prepare('words = ["hello"]'))
  compiler.commit(compiler.prepare('numbers = [1]'))
  raise "String completion missing" unless compiler.completion.candidates("text.st") == ["text.start_with?", "text.strip"]
  raise "join completion missing" unless compiler.completion.candidates("words.j") == ["words.join"]
  raise "join offered for numeric array" unless compiler.completion.candidates("numbers.j").empty?
  {
    'text += 1' => "Expected String for String += operand",
    'text.include?(1)' => "Expected String for String#include? argument",
    'text.upcase(:ascii)' => "locale/options are not supported",
    'words.join(nil)' => "Expected String for join separator",
    'numbers.join(",")' => "join requires Array<String>",
    '[["a"]].join' => "join requires Array<String>"
  }.each do |input, message|
    begin
      compiler.prepare(input)
      raise "accepted #{input}"
    rescue RustyRuby::Unsupported => error
      raise "wrong diagnostic: #{error.message}" unless error.message.include?(message)
    end
  end
  File.write(path, <<~'SOURCE')
    outcome = Result.of(String, String).ok("payload")
    case outcome
    in Ok(value)
      value += "!"
      puts value
    in Err(error)
      error += "?"
      puts error
    end
  SOURCE
  out, err, status = Open3.capture3(*cli, "run", path)
  raise "String += in Result arm failed: #{out}\n#{err}" unless status.success? && out == "payload!\n" && err.empty?
  puts "Text diagnostics/completion: supported receiver types, rejected options, and type mismatch recovery passed."

  if (engine = ENV["RUSTYRUBY_EVCXR"])
    input = <<~'SOURCE'
      names = [" alice ", "BOB", " carol "]
      clean = names.map { |name| name.strip.downcase }
      selected = clean.select { |name| name.include?("a") }
      message = "Selected: "
      old = message
      message += selected.join(", ")
      old
      message += 1
      message
      [].join
      message = "a"
      message += (message += "b")
      message
      \quit
    SOURCE
    expected = <<~'OUTPUT'
      => [" alice ", "BOB", " carol "]
      => ["alice", "bob", "carol"]
      => ["alice", "carol"]
      => "Selected: "
      => "Selected: "
      => "Selected: alice, carol"
      => "Selected: "
      => "Selected: alice, carol"
      => ""
      => "a"
      => "aab"
      => "aab"
    OUTPUT
    out, err, status = Open3.capture3(*cli, "repl", "--evcxr", engine, stdin_data: input)
    raise "live text failed:\n#{out}\n#{err}" unless status.success? && out == expected && err.include?("Expected String for String += operand") && !err.match?(/Runtime error:|Native evaluation failed/)
    puts "Live REPL: text chain, String +=, alias preservation, empty join, and rejection recovery passed."
  end
end
