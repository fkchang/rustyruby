require "open3"
require "rbconfig"
require "tmpdir"
require_relative "../lib/rustyruby/commands"
require_relative "../lib/rustyruby/repl_compiler"

module ScalarConversionVerification
  ROOT = File.expand_path("..", __dir__)
  CLI = [RbConfig.ruby, File.join(ROOT, "bin/rustyrb")].freeze

  module_function

  def parity(path, source)
    File.write(path, source)
    expected, ruby_error, ruby_status = Open3.capture3(RbConfig.ruby, path)
    output, error, status = Open3.capture3(*CLI, "run", path)
    raise "CRuby fixture failed: #{ruby_error}" unless ruby_status.success?
    raise "native scalar conversion failed: #{error}" unless status.success?
    raise "scalar conversion mismatch: #{expected.inspect} != #{output.inspect}" unless expected == output
  end

  def rejects(path, source, expected)
    File.write(path, source)
    RustyRuby::Application.new(path).compile
    raise "accepted unsupported conversion: #{source}"
  rescue RustyRuby::Unsupported => error
    raise "wrong diagnostic: #{error.message}" unless error.message.include?(expected) && error.message.include?("#{path}:")
  end

  def run
    Dir.mktmpdir("rustyruby-scalars-") do |directory|
      path = File.join(directory, "scalars.rb")
      parity(path, <<~'RUBY')
        samples = ["  -12_3xx", "1__2", "1_", "_12", "0xff", "0x_ff", "0b101", "09", "012", "0d19", "0o77", "z", "  + 12", "\v42x", "0Xf", "0xg", "0b2"]
        samples.each { |text| puts text.to_i }
        puts "0xff".to_i(0)
        puts "09".to_i(0)
        puts "012".to_i(0)
        puts "0b101".to_i(2)
        puts "0o77".to_i(8)
        puts "0d19".to_i(10)
        puts "0xff".to_i(16)
        puts "z".to_i(36)
        puts "-9223372036854775808".to_i
        puts "9223372036854775807".to_i
        p ["10x", "-2", "bad"].map(&:to_i)
        p [7, 12, 21].map(&:to_s)
        puts [7, 12, 21].map(&:to_s).join(",")
        p [true, false].map(&:to_s)
        p [1.5, 2.0].map(&:to_s)
        p ["a", "b"].map(&:to_s)
        puts 7.to_s
        puts true.to_s
        puts 1.5.to_s
        puts "hello".to_s
        puts :label.to_s
        p Integer("12x", 10, exception: false)
      RUBY

      rejects(path, "base = 16\nputs \"ff\".to_i(base)\n", "base must be a literal")
      rejects(path, "puts \"10\".to_i(1)\n", "base must be a literal")
      rejects(path, "puts 7.to_i\n", "to_i requires a String")
      File.write(path, "puts \"9223372036854775808\".to_i\n")
      _, error, status = Open3.capture3(*CLI, "run", path)
      raise "positive i64 overflow accepted: #{error}" if status.success? || !error.include?("integer outside i64 range in String#to_i")
      File.write(path, "puts \"-9223372036854775809\".to_i\n")
      _, error, status = Open3.capture3(*CLI, "run", path)
      raise "negative i64 overflow accepted: #{error}" if status.success? || !error.include?("integer outside i64 range in String#to_i")

      compiler = RustyRuby::ReplCompiler.new(File.join(directory, "session.rb"))
      compiler.commit(compiler.prepare('text = " 42x"'))
      compiler.commit(compiler.prepare('numbers = [7, 12, 21]'))
      compiler.commit(compiler.prepare('flag = true'))
      raise "String completion missing conversions" unless compiler.completion.candidates("text.to") == %w[text.to_f text.to_i text.to_s]
      raise "Boolean completion missing to_s" unless compiler.completion.candidates("flag.to") == ["flag.to_s"]
      cell = compiler.prepare("parsed = text.to_i\n")
      raise "REPL to_i type missing" unless cell.local_types[:parsed] == :int
      compiler.commit(cell)
      raise "Integer completion missing to_s" unless compiler.completion.candidates("parsed.to") == %w[parsed.to_f parsed.to_s]
      cell = compiler.prepare("labels = numbers.map(&:to_s)\n")
      raise "REPL numeric map to_s type missing" unless cell.local_types[:labels] == [:shared, [:vec, :string]]
    end
    puts "CRuby scalar parity, i64 overflow, diagnostics, and REPL compilation passed."
  end
end

ScalarConversionVerification.run
