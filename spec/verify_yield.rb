require "open3"
require "rbconfig"
require "tmpdir"
require_relative "../lib/rustyruby/commands"

module YieldVerification
  CLI = [RbConfig.ruby, File.expand_path("../bin/rustyrb", __dir__)].freeze

  def self.parity(path, source)
    File.write(path, source)
    ruby_out, ruby_err, ruby_status = Open3.capture3(RbConfig.ruby, path)
    native_out, native_err, native_status = Open3.capture3(*CLI, "run", path)
    raise "CRuby failed: #{ruby_err}" unless ruby_status.success?
    raise "RustyRuby failed: #{native_err}" unless native_status.success?
    raise "different results: #{ruby_out.inspect} != #{native_out.inspect}" unless ruby_out == native_out
  end

  def self.rejects(path, source, expected)
    File.write(path, source)
    RustyRuby::Application.new(path).compile
    raise "accepted unsupported block usage: #{source}"
  rescue RustyRuby::Unsupported => error
    raise "wrong diagnostic: #{error.message}" unless error.message.include?(expected) && error.message.include?("#{path}:")
  end
end

Dir.mktmpdir("rustyruby-yield-") do |directory|
  path = File.join(directory, "blocks.rb")
  YieldVerification.parity(path, <<~'RUBY')
    def around
      yield
      yield
    end
    def visit(name, number: 1)
      yield name, number
      yield "Vault", number + 1
    end
    def identity(value)
      yield value
    end
    total = 0
    labels = ["Lobby"]
    puts around { total += 1 }
    puts visit("Gallery") { |location, count| labels << location; total += count; location.upcase }
    puts total
    puts labels.join(" / ")
    puts identity(4) { |number| identity(number + 1) { |number| number * 2 } + number }
    puts identity("Crew", &:upcase)
    puts identity(7) { |value, missing| "#{value}/#{missing.nil?}" }
    title = "Navigator"
    puts identity(title) { |prior| title = "Pilot"; prior }
    puts title
    puts identity(labels) { |list| list << "Bridge"; list.length }
    puts labels.join(" / ")
    returned = identity(labels) { |list| list }
    returned << "Lab"
    puts labels.join(" / ")
    puts identity(labels, &:length)
  RUBY

  YieldVerification.parity(path, <<~'RUBY')
    def format_name(name, &format)
      format.call(name.strip)
    end
    def welcome(name, &formatter)
      format_name(name, &formatter)
    end
    def score(&callback)
      if block_given?
        callback.call(9)
      else
        "Pending"
      end
    end
    def maybe
      return yield if block_given?
      "Skipped"
    end
    def forwarded_optional(&callback)
      maybe(&callback)
    end
    def transform(values, &conform)
      values.map(&conform)
    end
    def nest(&callback)
      callback.call(callback.call(2))
    end
    def guarded(&callback)
      return if callback.nil?
      block_given? && callback.call(6)
    end
    def conditional(flag)
      if block_given? && flag
        yield
      else
        "Default"
      end
    end
    def fallback
      block_given? && yield || "Default"
    end
    class Door
      def initialize(name)
        @name = name
      end
      def visit(count, &report)
        report.call(@name, count)
      end
      def describe(&report)
        visit(3, &report)
      end
    end
    prefix = "Crew"
    puts welcome(" Ada ") { |name| "#{prefix} #{name}" }
    puts score
    puts score { |points| points + 2 }
    puts forwarded_optional
    puts forwarded_optional { 11 }
    puts transform(["Ada", "Grace"], &:upcase).join(", ")
    puts nest { |number| number * 2 }
    puts guarded
    puts guarded { |number| number + 2 }
    puts conditional(true)
    puts conditional(true) { "Visitor" }
    puts fallback
    puts fallback { "Crew" }
    door = Door.new("Bridge")
    puts door.describe { |name, count| "#{name}: #{count}" }
  RUBY

  YieldVerification.rejects(path, "def apply\n  yield\nend\napply\n", "yield requires a supplied block")
  YieldVerification.rejects(path, "def escape(&block)\n  block\nend\nescape { 1 }\n", "only be called or forwarded")
  YieldVerification.rejects(path, "def invoke\n  yield 1\n  yield \"x\"\nend\ninvoke { |x| x }\n", "same argument count and types")
  YieldVerification.rejects(path, "def invoke\n  yield 1\nend\ninvoke { |x| next x }\n", "next is unsupported in a helper block")
  YieldVerification.rejects(path, "def invoke(&)\n  yield\nend\ninvoke { 1 }\n", "expected a named &block parameter")
end

puts "CRuby parity and diagnostics verified for yield and helper blocks."
