require "open3"
require "tmpdir"

module ContractChecks
  ROOT = File.expand_path("..", __dir__)
  CLI = [RbConfig.ruby, File.join(ROOT, "bin/rustyrb")].freeze

  def self.success(*command)
    out, err, status = Open3.capture3(*command)
    raise "#{command.inspect}\n#{err}" unless status.success?
    out
  end

  def self.parity(path)
    expected = success(RbConfig.ruby, path)
    raise "output differs from CRuby for #{path}" unless success(*CLI, "run", path) == expected
    success(*CLI, "emit", "--pretty", path)
  end

  def self.invalid(path, source, message)
    File.write(path, source)
    _, err, status = Open3.capture3(*CLI, "emit", path)
    raise "expected #{message} for #{source}\n#{err}" if status.success? || !err.include?(message) || !err.include?(path)
  end

  def self.verify
    tutorial = parity(File.join(ROOT, "examples/tutorials/contracts.rb"))
    raise "missing slice" unless tutorial.include?("v_values: &[i64]")
    raise "fetch cloned its result" unless tutorial.include?("table.string_empty(")
    kernels = parity(File.join(ROOT, "experiments/ownership/kernels.rb"))
    raise "prefix allocated" unless kernels.include?('.starts_with("log")')
    raise "scratch table wasn't local" unless kernels.include?("v_counts.entry(")

    Dir.mktmpdir do |dir|
      file = File.join(dir, "contracts.rb")
      File.write(file, <<~'APP')
        # @rbs (Integer) -> Integer
        def unused(x)
          x + 1
        end

        class Scale
          # @rbs (Integer) -> Integer
          def double(n)
            n * 2
          end
        end

        def shared(n)
          counts = {0 => 2}
          copy = counts
          copy[0] = n
          counts.fetch(0, 0)
        end

        def escape
          table = {1 => 2}
          table
        end

        def fallback
          puts "evaluated"
          "default"
        end

        def separate(key, other)
          h = {0 => 2}
          h[key] = h.fetch(other, 1) + 4
          h.fetch(key, 0)
        end

        puts Scale.new.double(3)
        puts separate(0, 1)
        puts shared(7)
        puts escape.fetch(1, 0)
        puts "éclair".start_with?("é")
        puts "éclair".end_with?("")
        puts "éclair".delete_prefix("é")
        puts "éclair".delete_suffix("air")
        table = {1 => "one", 2 => ""}
        puts table.fetch(1, fallback).empty?
        puts table.fetch(2, "two").empty?
        puts table.fetch(3, "three").empty?
        table[1] = ""
        puts table.fetch(1, "one").empty?
      APP
      rust = parity(file)
      raise "unused contract skipped" unless rust.include?("fn rule_unused")
      raise "escaped table lost identity" unless rust.include?("fn rule_escape() -> R2rHash")
      sig = "# @rbs (Integer) -> Integer\n"
      invalid(file, sig + "def f(x) = x\nputs f(false)", "@rbs argument")
      invalid(file, sig + 'def f(x) = "x"', "@rbs return")
      invalid(file, sig + "def f(x, y) = x", "parameter count")
      invalid(file, "# @rbs (Integer) -> Integer junk\ndef f(x) = x", "invalid @rbs")
      invalid(file, "# @rbs (Object) -> Integer\ndef f(x) = 1", "unsupported @rbs")
      invalid(file, "# @rbs (Integer) -> Integer\ndef f(x:) = x", "positional")
      loan = "# @rbs (Array[Integer]) -> Integer\n# @rustyruby borrow: xs\n"
      ["xs", "other(xs)", "xs << 2", "alias_x = xs", "1.times { xs.sum }"].each do |use|
        invalid(file, loan + "def f(xs)\n  #{use}\n  0\nend", "cannot verify read-only borrow")
      end
      invalid(file, loan + "def f(ys) = 1", "borrow: parameter")
    end
    puts "Inline contracts, borrow checks, local tables and CRuby parity passed."
  end
end

ContractChecks.verify
