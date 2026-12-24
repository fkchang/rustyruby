# frozen_string_literal: true

require "open3"
require "rbconfig"
require "tmpdir"

module CharacterIterationChecks
  CLI = [RbConfig.ruby, File.expand_path("../bin/rustyrb", __dir__)]
  SCAN = <<~'APP'
    # @rbs (String, Array[String]) -> Integer
    # @rustyruby borrow: text
    def matches(text, wanted)
      hits = 0
      text.chars.each do |ch|
        next if ch == "!"
        hits += 1 if wanted.fetch(0) == ch
      end
      text.chars.each_with_index do |ch, index|
        hits += index if ch != "!"
      end
      hits
    end

    puts matches("!🍵e\u0301🍵", ["🍵"])
    puts matches("", ["茶"])
  APP

  PARITY = <<~'APP'
    def source
      puts "called"
      "aé茶🍵e\u0301\0"
    end

    def first_other(text, skip)
      text.chars.each do |letter|
        return letter if letter != skip
      end
      "none"
    end

    saved = []
    source.chars.each_with_index do |ch, index|
      saved << ch
      puts "#{index}:#{ch.length}:#{ch.upcase}"
      ch += "!"
      puts ch
    end
    puts saved.join("|")
    puts first_other("aa茶z", "a")
    puts first_other("", "x")

    text = "abc"
    text.chars.each do |ch|
      text = "replaced"
      puts ch
    end
    puts text
    text.chars.each_with_index do |letter, i|
      text += letter
      next if i == 0
      puts letter
    end
    puts text

    "ab".chars.each do |outer|
      "a🍵".chars.each do |inner|
        puts outer == inner
        puts "🍵" == inner
      end
    end
    words = ["left", "right"]
    words.fetch(0).chars.each do |ch|
      words[0] = "other"
      puts ch
    end
    puts words.fetch(0)
    returned = "é🍵".chars.each_with_index { |ch, index| puts index }
    p returned
    letters = "tea".chars
    letters << "!"
    puts letters.join
  APP

  def self.run(*command)
    out, err, status = Open3.capture3(*command)
    raise "#{command.inspect}: #{err}" unless status.success? && err.empty?
    out
  end

  def self.verify(path, input)
    File.write(path, input)
    expected = run(RbConfig.ruby, path)
    actual = run(*CLI, "run", path)
    raise "character iteration differs: #{actual.inspect} vs #{expected.inspect}" unless actual == expected
  end

  def self.check_scan(path)
    verify(path, SCAN)
    rust = run(*CLI, "emit", path)
    scan = rust.split("fn rule_matches", 2).fetch(1).split("fn main", 2).first
    raise "scan materialized characters" if scan.include?("collect::<Vec") || scan.include?(".to_string()")
  end
end

Dir.mktmpdir("character-iteration") do |dir|
  path = File.join(dir, "scan.rb")
  CharacterIterationChecks.check_scan(path)
  CharacterIterationChecks.verify(path, CharacterIterationChecks::PARITY)
end
puts "Character scans matched CRuby for Unicode, snapshots, escaping strings and control flow."
