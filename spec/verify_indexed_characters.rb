# frozen_string_literal: true

require "open3"
require "rbconfig"
require "tmpdir"

module IndexedCharacterChecks
  CLI = [RbConfig.ruby, File.expand_path("../bin/rustyrb", __dir__)].freeze
  READS = <<~'APP'
    def fallback
      puts "evaluated"
      "missing"
    end

    def checked_index
      puts "indexed"
      0
    end

    def same(word, other)
      letters = word.chars
      puts letters.fetch(checked_index) == other
      puts other != letters.fetch(0)
      puts letters.fetch(0) == "茶"
      puts "茶葉" != letters.fetch(0)
    end

    def lookup(word)
      letters = word.chars
      puts letters.length
      puts letters.empty?
      puts letters.fetch(0, fallback)
      puts letters.fetch(100, fallback)
      puts letters[-1] || "empty"
      puts letters[-100] || "short"
      puts letters[letters.length] || "end"
      saved = []
      letters.length.times do |i|
        saved << letters.fetch(i)
        puts letters[i] || "missing"
      end
      saved.join("|")
    end

    same("茶葉", "茶")
    same("茶葉", "茶葉")
    same("tea", "")
    puts lookup("ascii")
    puts lookup("")
    puts lookup("aé茶🍵e\u0301\0")
    digits = "1二3".chars
    puts digits.fetch(1)
    puts digits.fetch(2) == "3"
  APP

  SNAPSHOTS = <<~'APP'
    def changed(word)
      original = word.chars
      word += "!"
      puts original.length
      original[-1] || "none"
    end

    def escaped(word)
      result = word.chars
      result
    end

    def aliased(word)
      items = word.chars
      other = items
      other[0] = "updated"
      items.fetch(0)
    end

    def new_source
      puts "called"
      "é🍵"
    end

    puts changed("ab")
    puts escaped("tea").join
    puts aliased("hi")
    saved = new_source.chars
    puts saved.fetch(1)
    mutable = "ab".chars
    mutable << "c"
    puts mutable.join
    rebound = "xy".chars
    puts rebound.fetch(1)
    rebound = ["other"]
    puts rebound.fetch(0)
  APP

  def self.success(*command)
    out, err, status = Open3.capture3(*command)
    raise "#{command.inspect}: #{err}" unless status.success? && err.empty?
    out
  end

  def self.parity(file, source)
    File.write(file, source)
    expected = success(RbConfig.ruby, file)
    actual = success(*CLI, "run", file)
    raise "indexed chars: #{actual.inspect} vs #{expected.inspect}" unless actual == expected
    success(*CLI, "emit", file)
  end

  def self.verify(file)
    reads = parity(file, READS)
    raise "indexed locals still materialize" unless reads.scan("R2rIndexedChars::new(").size == 3
    snapshots = parity(file, SNAPSHOTS)
    raise "unsafe character view" if snapshots.include?("R2rIndexedChars::new(")
    check_failure(file, "1", "array index outside checked bounds")
    check_failure(file, "-1", "negative array index")
  end

  def self.check_failure(file, index, message)
    File.write(file, "letters = \"🍵\".chars\nputs letters.fetch(#{index}) == \"🍵\"\n")
    _, err, status = Open3.capture3(*CLI, "run", file)
    raise "missing checked fetch: #{err}" if status.success? || !err.include?(message)
  end
end

Dir.mktmpdir("indexed-chars") { |dir| IndexedCharacterChecks.verify(File.join(dir, "main.rb")) }
puts "Indexed characters matched CRuby, preserving snapshots, optional reads and checked fetch."
