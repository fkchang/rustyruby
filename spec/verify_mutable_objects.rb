require "open3"
require "rbconfig"
require "tmpdir"
require_relative "../lib/rustyruby/commands"

module MutableObjectChecks
  CLI = [RbConfig.ruby, File.expand_path("../bin/rustyrb", __dir__)].freeze
  CLASS = <<~'RUBY'
    class Meter
      attr_reader :name
      attr_accessor :count, :enabled, :note
      attr_writer :label

      def initialize(name, count)
        @name = name
        self.count = count
        @enabled = false
        @label = "initial"
        @nil_cache = nil
      end

      def bump
        @count += 1
      end

      def stay_zero
        @count ||= next_count
      end

      def next_count
        puts "COUNT FALLBACK"
        30
      end

      def gate
        @enabled &&= enable
      end

      def cold_gate
        @cold &&= enable
      end

      def enable
        puts "ENABLE"
        true
      end

      def false_cache
        @false_cache ||= compute_false
      end

      def compute_false
        puts "FALSE FALLBACK"
        false
      end

      def nil_result
        @nil_result ||= compute_nil
      end

      def compute_nil
        puts "NIL FALLBACK"
        nil
      end

      def badge
        @nil_cache ||= compute_badge
      end

      def compute_badge
        puts "BADGE #{@name}"
        @name.upcase
      end

      def reset
        @nil_cache = nil
      end

      def code=(value)
        @label = value
        "custom setter returned"
      end

      def display_label
        @label
      end

      def same
        self
      end
    end
  RUBY

  PROGRAM = <<~'RUBY'
    def bump(item)
      item.bump
    end

    def find_meter(item)
      puts "RECEIVER"
      item
    end

    meter = Meter.new("Ada", 0)
    other = Meter.new("Grace", 0)
    p meter.stay_zero
    p meter.gate
    p meter.cold_gate
    p meter.false_cache
    p meter.false_cache
    p meter.nil_result
    p meter.nil_result
    p meter.badge
    p meter.badge
    p other.badge
    p meter.reset
    p meter.badge

    alias_meter = meter.same
    p bump(alias_meter)
    tapped = meter.tap do |item|
      item.count += 2
      item.enabled ||= item.enable
      item.enabled &&= false
      item.label = "new label"
    end
    p find_meter(tapped).count += tapped.bump
    p meter.count
    p alias_meter.enabled
    p alias_meter.display_label
    p (tapped.code = "external")
    p meter.display_label
    p (meter.note = "checked")
    p alias_meter.note
    p other.note
    p other.count
    p other.name
  RUBY

  def self.rejects(compiler, source, message)
    compiler.prepare(source)
    raise "accepted unsupported input: #{source}"
  rescue RustyRuby::Unsupported => error
    raise "wrong diagnostic: #{error.message}" unless error.message.include?(message)
  end

  def self.compiler_checks(directory)
    compiler = RustyRuby::ReplCompiler.new(File.join(directory, "session.rb"))
    compiler.commit(compiler.prepare(CLASS))
    constructor = compiler.prepare('meter = Meter.new("Ada", 0)')
    raise "missing object layout" unless constructor.rust.include?("struct O_Meter")
    compiler.commit(constructor)
    raise "missing writer completion" unless compiler.completion.candidates("meter.la").include?("meter.label=")
    compiler.commit(compiler.prepare("alias_meter = meter"))
    compiler.commit(compiler.prepare("alias_meter.count = 4"))
    memo = compiler.prepare("meter.badge")
    raise "memoization redefined a live type" if memo.rust.include?("struct O_Meter")
    compiler.commit(memo)
    compiler.commit(compiler.prepare("alias_meter.false_cache"))
    rejects(compiler, 'meter.count = "wrong"', "Expected Integer for instance variable @count, received String")
    rejects(compiler, 'meter.name = "wrong"', "attribute name is read-only")
    rejects(compiler, "meter.label", "unsupported call label")
    rejects(compiler, "meter.enabled += 1", "attribute += requires an initialized numeric field")
    compiler.commit(compiler.prepare('meter.note = "checked"'))
    rejects(compiler, "meter.note = true", "Expected Optional<String> for instance variable @note, received Boolean")
    compiler.commit(compiler.prepare("alias_meter.count += 2"))
    compiler.commit(compiler.prepare("meter.reset"))
    compiler.commit(compiler.prepare("pp meter"))
  end

  def self.native_checks(directory)
    path = File.join(directory, "mutable.rb")
    File.write(path, CLASS + PROGRAM)
    expected, ruby_error, ruby_status = Open3.capture3(RbConfig.ruby, path)
    output, error, status = Open3.capture3(*CLI, "run", path)
    raise "mutable object parity failed:\n#{output}\n#{error}\nCRuby:\n#{expected}\n#{ruby_error}" unless
      status.success? && ruby_status.success? && output == expected && error == ruby_error
  end

  def self.live_checks(engine)
    input = CLASS + <<~'RUBY'
      meter = Meter.new("Ada", 0)
      alias_meter = meter
      alias_meter.count = 5
      puts meter.count
      puts meter.badge
      puts alias_meter.badge
      puts alias_meter.false_cache
      puts meter.false_cache
      meter.reset
      puts alias_meter.badge
      alias_meter.count = "wrong"
      puts meter.count
      \quit
    RUBY
    output, error, status = Open3.capture3(*CLI, "repl", "--evcxr", engine, stdin_data: input)
    expected = "5\nBADGE Ada\nADA\nADA\nFALSE FALLBACK\nfalse\nFALSE FALLBACK\nfalse\nBADGE Ada\nADA\n5\n"
    printed = output.lines.reject { |line| line.start_with?("=> ") }.join
    raise "live mutation session failed: #{output.inspect}\n#{error}" unless status.success? && printed == expected
    raise "missing rejected-write diagnostic: #{error}" unless error.include?("Expected Integer for instance variable @count, received String")
  end
end

Dir.mktmpdir("rustyruby-mutable-objects-") do |directory|
  MutableObjectChecks.native_checks(directory)
  MutableObjectChecks.compiler_checks(directory)
end
if (engine = ENV["RUSTYRUBY_EVCXR"])
  MutableObjectChecks.live_checks(engine)
end
puts "Mutable object attributes and memoization matched CRuby; REPL lowering and rejection recovery passed."
