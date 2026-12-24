# frozen_string_literal: true

require_relative "run"

module EscapeStudy
  module Checks
    module_function

    SAFE = <<~'APP'
      def wide(text)
        text.length > 1
      end

      def inspect_field(text)
        if text.empty?
          false
        else
          wide(text)
        end
      end

      def examine(text)
        row = text.chomp.split("|", -1)
        puts inspect_field(row.fetch(1))
        visible = text
        puts inspect_field(visible)
        result = text.upcase
        result
      end

      def counts(text)
        tokens = text.split(" ")
        frequencies = tokens.tally
        results = []
        tokens.each do |token|
          results << frequencies.fetch(token)
        end
        results.join(",")
      end

      puts examine("x|é茶\r\n")
      puts examine("x|\n")
      puts counts("  a\tb\v茶  a  ")
      puts counts("")
    APP

    ESCAPES = <<~'APP'
      def identity(value)
        value
      end

      def recover(text)
        row = text.split("|", -1)
        identity(row.fetch(1))
      end

      def changed(text)
        values = text.split(" ")
        other = values
        other << "retained"
        values.join(",")
      end

      def snapshot(text)
        parts = text.split("|", -1)
        text += "changed"
        puts parts.fetch(1)
        text
      end

      def copy(text)
        alias_text = text
        alias_text += "!"
        puts text
        alias_text
      end

      def captured(text)
        copy = text
        1.then { |n| copy.length + n }
      end

      def maybe_keep(value, keep)
        return value if keep
        "unused"
      end

      def branch(text)
        copy = text
        maybe_keep(copy, true)
      end

      Box = Data.define(:name)
      def store(text)
        copy = text
        Box.new(copy).name
      end

      def names(text)
        tokens = text.split(" ")
        counts = tokens.tally
        counts.keys.join(",")
      end

      puts recover("x|retained")
      puts changed("a b")
      puts snapshot("old|value")
      puts copy("original")
      puts names("b a b")
      puts captured("callback")
      puts branch("retained")
      puts store("field")
    APP

    def parity(dir, file, mode)
      runner = Runner.new(mode)
      binary = File.join(dir, mode)
      build = runner.build(file, binary)
      expected = MatcherStudy.run(RbConfig.ruby, file)
      abort "#{mode} output differs" unless MatcherStudy.run(binary) == expected
      build.fetch("decisions", []).map(&:last)
    end

    def check_cases(parent, name, source)
      dir = File.join(parent, name)
      Dir.mkdir(dir)
      file = File.join(dir, "input.rb")
      File.write(file, source)
      Runner::MODES.to_h { |mode| [mode, parity(dir, file, mode)] }
    end

    def check_plans(dir)
      safe = check_cases(dir, "safe", SAFE)
      required = ["borrow read-only alias", "move final String", "unique array", "local tally with borrowed keys"]
      abort "missing optimized cases: #{safe}" unless (required - safe.fetch("full")).empty?
      abort "local pass crossed helper boundary" if safe["local"].include?("borrow read-only alias")
      abort "missed transitive borrow" unless safe["full"].count("borrow split fields") == 2
      abort "unexpected escape optimization" unless check_cases(dir, "escapes", ESCAPES).values.all?(&:empty?)
    end
  end
end

Dir.mktmpdir("escape-check") { |dir| EscapeStudy::Checks.check_plans(dir) }
puts "CRuby, stock, local and full builds agree on reads, returns, rebinding, aliases and ordered keys."
