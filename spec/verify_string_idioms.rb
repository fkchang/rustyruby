require "open3"
require "rbconfig"
require "tmpdir"
require_relative "../lib/rustyruby/commands"
require_relative "../lib/rustyruby/repl_compiler"

cli = [RbConfig.ruby, File.expand_path("../bin/rustyrb", __dir__)]
source = <<~'RUBY'
  ["", "bANANA", "  aBC", "123ABC", "élÈVE", "ßETA", "ﬃSH", "ǳUNG", "ᾀΠΟ", "ᾷΠΟ", "ᲗᲑ", "İSTANBUL", "ΟΣ", "🦀É"].each do |word|
    puts word.capitalize
  end

  text = "Banana!!"
  puts text.tr("a-z", "A-Z")
  puts text.tr("an", "1")
  puts text.tr("an", "")
  puts text.tr("^a", "*+")
  puts text.tr("^a", "")
  puts text.tr("", "z-a")
  puts "".tr("z-a", "z-a")
  puts text
  puts "abc".tr("aba", "xyz")
  puts "abc".tr("a", "xz-a")
  puts "abc".tr("a-c", "^a")
  puts "a-c^\\d".tr("a\\-c\\^\\\\", "12345")
  puts "a-c^\\d".tr("^", "!")
  puts "a-c^\\d".tr("\\", "!")
  puts "œéêè🦀🦀".tr("è-ê🦀", "XYZ!")
  puts "abc".tr("a-c", "α-γ")
  puts "abc".tr("^b", "Ā")
  puts "abc".tr("^Ā", "🦀")
  puts "\uD7FF\uE000\uE001".tr("\uD7FF-\uE001", "abc")
  puts "a\0a".tr("\0", "-")

  puts "mississippi".squeeze
  puts "🦀🦀ééññ  ...".squeeze
  puts "🦀🦀ééññ  ...".squeeze("é-ñ")
  puts "🦀🦀ééññ  ...".squeeze("^é-ñ")
  puts "🦀🦀".squeeze("^a", "🦀")
  puts "🦀🦀".squeeze("🦀", "^a")
  puts "aabbccdd".squeeze("a-c", "b-d")
  puts "aabbccdd".squeeze("a-c", "^bc")
  puts "aabbccdd".squeeze("^a", "^d")
  puts "aabbccdd".squeeze("")
  puts "aa^^---\\\\bb".squeeze("\\^\\-\\\\")
  puts "aa^^---\\\\bb".squeeze("^")
  puts "aa^^---\\\\bb".squeeze("\\")
  puts "\0\0a\0\0".squeeze
  puts ["", "HELLO", "ReDD"].map { |word| word.capitalize.squeeze }

  def observed(text)
    puts text
    text
  end
  puts observed("ABC").capitalize
  puts observed("abbc").tr(observed("a-c"), observed("X-Z"))
  puts observed("aabb").squeeze(observed("ab"), observed("^b"))
  receiver = "abc"
  puts receiver.tr(if true; receiver = "def"; receiver; else; ""; end, "X")
  puts receiver
RUBY

Dir.mktmpdir("rustyruby-string-idioms-") do |directory|
  path = File.join(directory, "main.rb")
  File.write(path, source)
  expected, ruby_error, ruby_status = Open3.capture3(RbConfig.ruby, path)
  output, error, status = Open3.capture3(*cli, "run", path)
  unless ruby_status.success? && status.success? && output.b == expected.b && error == ruby_error
    raise "String idioms differ from CRuby:\n#{output}\n#{error}\nCRuby:\n#{expected}\n#{ruby_error}"
  end

  compiler = RustyRuby::ReplCompiler.new(File.join(directory, "session.rb"))
  compiler.commit(compiler.prepare('text = "aaBB"'))
  %w[capitalize squeeze tr].each do |method|
    candidates = compiler.completion.candidates("text.#{method}")
    raise "Missing String##{method} completion: #{candidates.inspect}" unless candidates.include?("text.#{method}")
  end
  compiler.commit(compiler.prepare('changed = text.capitalize.tr("a-z", "A-Z").squeeze'))
  raise "String idioms lost REPL result type" unless compiler.completion.candidates("changed.tr").include?("changed.tr")

  {
    'text.capitalize(:ascii)' => "Locale/options are not supported",
    'text.tr("a")' => "tr requires two String arguments",
    'text.tr("a", false)' => "Expected String for tr argument",
    'text.squeeze(1)' => "Expected String for squeeze argument",
    'text.squeeze { 1 }' => "squeeze accepts zero or more String arguments and no block"
  }.each do |input, message|
    begin
      compiler.prepare(input)
      raise "Accepted #{input}"
    rescue RustyRuby::Unsupported => diagnostic
      raise "Wrong diagnostic: #{diagnostic.message}" unless diagnostic.message.include?(message)
    end
  end

  {
    'text.tr(pattern, "x")' => 'invalid range "z-a" in string transliteration',
    'text.tr("a-z", pattern)' => 'invalid range "z-a" in string transliteration',
    'text.squeeze(pattern)' => 'invalid range "z-a" in string transliteration',
    'text.tr("^a", "🦀")' => "string transliteration produced an invalid UTF-8 byte",
    'text.tr("a-c", "\uD7FF-\uE001")' => "string transliteration produced an invalid Unicode scalar"
  }.each do |expression, message|
    File.write(path, "text = \"abc\"\npattern = \"z-a\"\nputs #{expression}\n")
    _, error, status = Open3.capture3(*cli, "run", path)
    if status.success? || !error.include?(message)
      raise "Missing diagnostic for #{expression}: #{error}"
    end
  end
end

puts "String capitalize, tr, and squeeze matched CRuby. Diagnostics and REPL completion passed."
