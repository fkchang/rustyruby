require "fileutils"
require "open3"
require "rbconfig"
require "tmpdir"

module AssignmentReturnChecks
  CLI = [RbConfig.ruby, File.expand_path("../bin/ruby2rust", __dir__)]

  def self.capture(*args)
    out, err, status = Open3.capture3([args.first, args.first], *args.drop(1))
    [out, err, status.exitstatus]
  end

  def self.verify
    Dir.mktmpdir("ruby2rust-assignment-") do |directory|
      source = File.join(directory, "cases.rb")
      File.write(source, <<~RUBY)
        def increment(value)
          value += 2
        end
        def borrowed_tail
          values = [7]
          alias_values = values
          alias_values.fetch(0)
        end
        def borrowed_string_tail
          values = ["hello"]
          alias_values = values
          alias_values.fetch(0)
        end
        def conditional_tail(flag)
          if flag
            values = [11]
            alias_values = values
            alias_values.fetch(0)
          else
            22
          end
        end
        count = 0
        while count < 3
          count += 1
        end
        puts count
        puts increment(10)
        amount = 1.5
        amount += 2
        puts amount
        x = 1
        x += (x += 1)
        puts x
        puts borrowed_tail
        puts borrowed_string_tail
        puts conditional_tail(true)
        puts conditional_tail(false)
      RUBY
      expected = "3\n12\n3.5\n3\n7\nhello\n11\n22\n"
      ruby = capture(RbConfig.ruby, source)
      native = capture(*CLI, "run", source)
      raise "CRuby mismatch #{ruby.inspect}" unless ruby == [expected, "", 0]
      raise "native mismatch #{native.inspect}" unless native == ruby

      # No helper/loop should be needed to select the general compiler path.
      File.write(source, "count = 1\ncount += 2\nputs count\n")
      raise "top-level += failed" unless capture(*CLI, "run", source) == ["3\n", "", 0]
      File.write(source, "count = 1\ncount += true\nputs count\n")
      _, error, status = capture(*CLI, "emit", source)
      raise "type mismatch accepted" unless status != 0 && error.include?("#{source}:2:")
      File.write(source, "count = 9223372036854775807\ncount += 1\nputs count\n")
      _, error, status = capture(*CLI, "run", source)
      raise "integer overflow unchecked" unless status != 0 && error.include?("integer outside int range")
    end
    puts "Local +=, evaluation order, type/overflow checks, and owned scalar/string/branch returns passed."
  end
end

AssignmentReturnChecks.verify
