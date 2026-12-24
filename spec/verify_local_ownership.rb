# frozen_string_literal: true

require "open3"
require "rbconfig"
require "tmpdir"

module LocalOwnershipChecks
  CLI = [RbConfig.ruby, File.expand_path("../bin/rustyrb", __dir__)].freeze
  LOCAL = <<~'APP'
    def report(text)
      words = text.split(" ")
      counts = words.tally
      labels = []
      words.each do |word|
        if counts.fetch(word) > 1
          labels << word
        end
      end
      labels.join("|")
    end

    def read(text)
      view = text
      puts view.length
      fields = text.chomp.split("::", -1)
      puts fields.fetch(1).empty?
      result = text.upcase
      result
    end

    puts report(" a  b\tc\v茶 茶\fa  ")
    puts report("")
    puts read("a::\r\n")
    puts read("tea::🍵\n")
    input = "one two"
    input.split.each { |word| puts word }
  APP

  ESCAPES = <<~'APP'
    def keep(value)
      value
    end

    def alias_change(text)
      words = text.split
      copy = words
      copy << "extra"
      words.join("|")
    end

    def snapshot(text)
      fields = text.split("|", -1)
      text += "changed"
      puts fields.fetch(1).empty?
      text
    end

    def ordered(text)
      words = text.split
      counts = words.tally
      counts.keys.join("|")
    end

    def retain(text)
      words = text.split
      keep(words.fetch(0))
    end

    def captured(text)
      labels = []
      puts text.then { |item| labels << item; labels.length }
      labels.join
    end

    def shadow(text)
      words = text.split
      ["two"].each { |words| puts words.length }
      words.each { |word| puts word }
      words.length
    end

    def keep_buffer(value)
      buffer = []
      other = buffer.push(value)
      other << "extra"
      buffer.join(",")
    end

    def rebind(text, replace)
      view = text
      if replace
        text = "other"
      end
      puts text
      view.length
    end

    puts alias_change("before")
    puts snapshot("alpha|")
    puts ordered("b a b c")
    puts retain("keep this")
    puts captured("saved")
    puts shadow("one two")
    puts keep_buffer("one")
    puts rebind("old", true)
    puts rebind("old", false)
  APP

  def self.success(*command)
    out, err, status = Open3.capture3(*command)
    raise "#{command.inspect}: #{err}" unless status.success? && err.empty?
    out
  end

  def self.parity(path, source)
    File.write(path, source)
    expected = success(RbConfig.ruby, path)
    actual = success(*CLI, "run", path)
    raise "local storage differs: #{actual.inspect} vs #{expected.inspect}" unless actual == expected
    success(*CLI, "emit", path)
  end

  def self.missing_key(path)
    File.write(path, <<~'APP')
      def missing(input)
        words = input.split
        counts = words.tally
        counts.fetch("absent")
      end
      puts missing("first second")
    APP
    _, error, status = Open3.capture3(*CLI, "run", path)
    raise "unchecked local key: #{error}" if status.success? || !error.include?("key not found")
  end

  def self.verify(path)
    rust = parity(path, LOCAL)
    raise "expected borrowed words, fields and direct loop" unless rust.scan("collect::<Vec<&str>>").size == 3
    raise "expected local counts" unless rust.include?("counts.entry(word)")
    raise "expected locally owned buffer" if rust.include?("Rc::new")
    raise "expected borrowed alias" unless rust.include?("let v_view: &str")
    raise "final result copied" if rust.include?("(v_result).clone()")

    missing_key(path)
    fallback = parity(path, ESCAPES)
    raise "escaped a borrowed field" if fallback.include?("collect::<Vec<&str>>")
    raise "expected ordered hash" unless fallback.include?("R2rHash::new")
    raise "snapshot borrowed a changing source" if fallback.include?("let v_view: &str")
  end
end

Dir.mktmpdir("local-ownership") { |dir| LocalOwnershipChecks.verify(File.join(dir, "main.rb")) }
puts "Local storage and fallback paths matched CRuby across aliases, branches, captures and helper returns."
