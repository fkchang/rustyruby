require "open3"
require "rbconfig"
require "tmpdir"
require_relative "../lib/rustyruby/commands"
require_relative "../lib/rustyruby/repl_compiler"

ruby = RbConfig.ruby
cli = [ruby, File.expand_path("../bin/rustyrb", __dir__)]
source = <<~'RUBY'
  text = "Ada [ENG-012] and Matz [DES-007]"
  p text.match?(/eng-\d+/i)
  p (/eng-\d+/i.match?(text))
  p text.match?(/\AENG/)
  p text !~ /parking/
  p /Matz/ !~ text
  p text =~ /Matz/
  p /nobody/ =~ text
  p "é😊 badge" =~ /badge/
  p /badge/ =~ "😊badge"
  p "found" =~ (/found/)
  puts "match at zero" if "badge" =~ /badge/
  puts "no match" unless (/none/ =~ "badge")
  p "head\nbadge\ntail".match?(/^badge$/)
  p "head\nbadge\ntail".match?(/\Abadge\z/)
  p "a\nb".match?(/a.b/)
  p "a\nb".match?(/a.b/m)
  p "a/b".match?(/a\/b/)
  p "a/b".match?(%r{a/b})
  p "a}b".match?(%r{a\}b})
  p "a b".match?(/a\x20b/)
  p "é😊".match?(/\u{e9 1f60a}/)
  p "١é".match?(/\d|\w/)
  p "Kſ".match?(/[\w]+/i)
  p "Kſ".match?(/\w/i)
  p "Kſ".match?(/[^\W]+/i)
  p "١é".match?(/[\d\w]/)
  p "١é".match?(/[^\d\w]/)
  p "A z".scan(/[\S]+/)
  p "da 2z".scan(/\h+/)
  p text.scan(/[A-Z]{3}-\d{3}/)
  p text.scan(/([A-Z]{3})-(\d{3})/)
  p "a; ab; a".scan(/(a)(b)?/)
  p "none".scan(/(a)(b)/)
  p "abc".scan(/(?:x|a)/)
  p "abc".scan(/a*/)
  p "abc".scan(//)
  p "a\n".scan(/^/)
  p "a\n".scan(/$/)
  p text.sub(/[A-Z]{3}-(\d{3})/, 'ID:\1')
  p text.gsub(/([A-Z]{3})-(\d{3})/, '\2:\1')
  p "aba".gsub(/(b)(z)?/, "<\\0|\\&|\\1|\\2|\\9|\\+|$1|\\x|\\\u0060|\\'>")
  p "aba".sub(/(b)/, "<\\\\1|\\10>")
  p "abc".gsub(/z/, "X")
  puts "é😊".gsub(//, "-")
  puts "a\n".gsub(/^/, ">")
  p "ab".gsub(/a*/, "-")
  p "abcabc".sub("ab", "X")
  text = "abc"
  p text.gsub(/b/, text += "!")
  p text
RUBY

Dir.mktmpdir("rustyruby-regex-") do |directory|
  path = File.join(directory, "main.rb")
  File.write(path, source)
  expected, expected_errors, ruby_status = Open3.capture3(ruby, path)
  actual, errors, status = Open3.capture3(*cli, "run", path)
  unless status.success? && ruby_status.success? && actual.b == expected.b && errors == expected_errors
    raise "Regular expression parity failed:\n#{actual}\n#{errors}\nCRuby:\n#{expected}\n#{expected_errors}"
  end

  dependency = RustyRuby::Commands.program(path).dependencies.fetch("regex")
  raise "regex Cargo dependency missing" if dependency.empty?
  File.write(path, 'p "abc".gsub("b", "X")')
  raise "literal replacement depends on Cargo" unless RustyRuby::Commands.program(path).dependencies.empty?

  {
    'p "x".match?("x")' => "regular expression literal",
    'p "x".scan(/x/) { |match| match }' => "accepts one argument and no block",
    'p "x".match?(/x/, 1)' => "accepts one argument and no block",
    'p "x".sub(/x/) { |match| match }' => "String replacement, with no block",
    'p "x".gsub(/x/, 7)' => "Expected String for gsub replacement",
    'p "x".match?(/#{1}/)' => "interpolated regular expressions",
    'p "x".match?(/x/x)' => "regular expression options",
    'p "x".match?(/(?=x)/)' => "lookaround is not supported",
    'p "x".match?(/(x)\1/)' => "pattern backreferences",
    'p "x".match?(/[a-z&&[^y]]/)' => "class set operations",
    'p "x".match?(/[\w\s]/i)' => "case-insensitive classes cannot combine",
    'p "x".match?(/(?:^x)/)' => "^ is supported only at the start",
    'p "x".match?(/\Z/)' => "escape is not supported",
    'p /(?<letter>x)/ =~ "x"' => "named captures",
    'p "x" =~ /x/; p $1' => "match globals",
    'pattern = /x/' => "regular expression literals are only supported as operands"
  }.each do |input, message|
    File.write(path, input)
    begin
      RustyRuby::Commands.program(path)
      raise "accepted #{input}"
    rescue RustyRuby::Unsupported => error
      raise "wrong diagnostic for #{input}: #{error.message}" unless error.message.include?(message)
    end
  end

  compiler = RustyRuby::ReplCompiler.new(File.join(directory, "session.rb"))
  compiler.commit(compiler.prepare('text = "badge"'))
  begin
    compiler.prepare('text.match?(/badge/)')
    raise "accepted regex in the REPL"
  rescue RustyRuby::Unsupported => error
    raise "wrong REPL diagnostic: #{error.message}" unless error.message.include?("require Cargo dependencies and are unavailable in the REPL")
  end
  raise "REPL offers regex completion" if compiler.completion.candidates("text.mat").include?("text.match?")

  puts "Regular expression operations matched CRuby; dependency isolation and diagnostics passed."
end
