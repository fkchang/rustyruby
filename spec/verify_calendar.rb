require "open3"
require "rbconfig"
require "tmpdir"
require_relative "../lib/rustyruby/commands"
require_relative "../lib/rustyruby/repl_compiler"

module CalendarVerification
  ROOT = File.expand_path("..", __dir__)
  CLI = [RbConfig.ruby, File.join(ROOT, "bin/rustyrb")].freeze

  module_function

  def parity(path, source, environment = {})
    File.write(path, source)
    expected, ruby_error, ruby_status = Open3.capture3(environment, RbConfig.ruby, path)
    output, error, status = Open3.capture3(environment, *CLI, "run", path)
    raise "CRuby calendar fixture failed: #{ruby_error}" unless ruby_status.success?
    raise "native calendar failed: #{error}" unless status.success? && error.empty?
    raise "calendar parity differs: #{expected.inspect} != #{output.inspect}" unless output == expected
  end

  def run
    Dir.mktmpdir("rustyruby-calendar-") do |directory|
      path = File.join(directory, "calendar.rb")
      parity(path, <<~'RUBY')
        require 'date'
        def stamp(time)
          time.to_i
        end
        puts stamp(Time.at(-1))
        puts Time.at(0).to_i
        puts Time.utc(2024, 2, 29).to_i
        start = Time.at(10)
        puts (start + 90 - start)
        puts (start - 2).to_i
        first = Date.new(2024, 2, 28)
        puts first
        puts first + 1
        puts first + 2
        puts ((first + 2) - first) == 2
        puts first - 1
        class Schedule
          def initialize(day)
            @day = day
          end
          def next_day
            @day + 1
          end
        end
        puts Schedule.new(first).next_day
        puts Date.today.to_s
      RUBY
      parity(path, "require 'date'\nputs Date.new(2024, 3, 9) + 1\nputs Date.new(2024, 11, 2) + 1\n", {"TZ" => "America/New_York"})
      File.write(path, "require 'date'\nputs Date.yesterday\n")
      yesterday, error, status = Open3.capture3(*CLI, "run", path)
      raise "Date.yesterday failed: #{error}" unless status.success? && error.empty?
      expected_yesterday, = Open3.capture3(RbConfig.ruby, "-rdate", "-e", "puts Date.today - 1")
      raise "Date.yesterday differs" unless yesterday == expected_yesterday
      File.write(path, "puts Time.now.to_i\n")
      compiled = RustyRuby::Application.new(path).compile
      raise "Time.now pulled in chrono" unless compiled.dependencies.empty?
      {
        "puts Time.at('1').to_i\n" => "Expected Integer for calendar argument",
        "require 'date'\nputs Date.new(2024, 2)\n" => "Date.new requires year, month, day",
        "puts Date.new(2024, 2, 29)\n" => "Date requires require 'date'",
      }.each do |source, expected|
        File.write(path, source)
        begin
          RustyRuby::Application.new(path).compile
          raise "accepted #{source}"
        rescue RustyRuby::Unsupported => error
          raise "wrong diagnostic: #{error.message}" unless error.message.include?(expected)
        end
      end
      File.write(path, "require 'date'\nputs Date.new(2024, 2, 30)\n")
      _, error, status = Open3.capture3(*CLI, "run", path)
      raise "invalid date accepted" if status.success? || !error.include?("invalid calendar date")
      File.write(path, "puts (Time.at(1) + 9223372036854775807).to_i\n")
      _, error, status = Open3.capture3(*CLI, "run", path)
      raise "time duration overflow accepted" if status.success? || !error.include?("Time arithmetic outside supported range")

      compiler = RustyRuby::ReplCompiler.new(File.join(directory, "session.rb"))
      cell = compiler.prepare("start = Time.now\n")
      raise "REPL Time type or inspection missing" unless cell.local_types[:start] == :time && cell.rust.include?("Time({})")
      compiler.commit(cell)
      cell = compiler.prepare("deadline = start + 90\n")
      raise "REPL Time shift missing" unless cell.local_types[:deadline] == :time
      compiler.commit(cell)
      cell = compiler.prepare("seconds = deadline - start\n")
      raise "REPL Time difference missing" unless cell.local_types[:seconds] == :float
      raise "Time completion missing" unless compiler.completion.candidates("start.to") == ["start.to_i"]
    end
    puts "Calendar parity, validation, std-only REPL Time, and timezone transition checks passed."
  end
end

CalendarVerification.run
