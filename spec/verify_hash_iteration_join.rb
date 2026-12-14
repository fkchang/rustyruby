require "open3"
require "rbconfig"
require "tmpdir"
require_relative "../lib/rustyruby/commands"
require_relative "../lib/rustyruby/repl_compiler"

module HashIterationJoinVerification
  ROOT = File.expand_path("..", __dir__)
  CLI = [RbConfig.ruby, File.join(ROOT, "bin/rustyrb")].freeze

  module_function

  def parity(path, source)
    File.write(path, source)
    expected, ruby_error, ruby_status = Open3.capture3(RbConfig.ruby, path)
    output, error, status = Open3.capture3(*CLI, "run", path)
    raise "CRuby fixture failed: #{ruby_error}" unless ruby_status.success?
    raise "native Hash/join failed: #{error}" unless status.success?
    raise "Hash/join output differs: #{expected.inspect} != #{output.inspect}" unless expected == output
  end

  def rejects(path, source, expected)
    File.write(path, source)
    RustyRuby::Application.new(path).compile
    raise "accepted unsupported Hash/join form: #{source}"
  rescue RustyRuby::Unsupported => error
    raise "wrong diagnostic: #{error.message}" unless error.message.include?(expected) && error.message.include?("#{path}:")
  end

  def run
    Dir.mktmpdir("rustyruby-hash-join-") do |directory|
      path = File.join(directory, "main.rb")
      parity(path, <<~'RUBY')
        hash = {a: 1, b: 2, c: 3}
        alias_hash = hash
        returned = hash.each_with_index do |(key, value), index|
          puts "#{index}:#{key}=#{value}"
          alias_hash[:c] = 9 if key == :a
          next if index == 1
          puts "seen=#{key}"
        end
        returned[:a] = 7
        puts hash[:a]
        puts hash[:c]
        hash.each_with_index { |pair, index| p pair; puts index }
        hash.each_with_index { puts "visited" }
        puts [7, -2, 3].join(":")
        puts [true, false].join("|")
        puts [1.5, 2.0].join(",")
        puts [:a, :b].join("-")
        puts ["a", "b"].join("-")
        puts [[1, 2], [3, 4]].join("-")
        puts [["a", "b"], ["c"]].join("-")
        puts [].join(",")
        puts [[]].join(",")
        puts [[], []].join(",")
        nested = [[]]
        puts nested.join(",")
        maybe = {a: "A"}
        optional = [maybe[:a], maybe[:b]]
        puts optional.join("-")
        puts [optional, optional].join("/")
      RUBY

      parity(path, "puts :a == :a\nputs :a != :b\n")

      rejects(path, "h = Hash.new\nh.each_with_index { |(key, value), index| puts key }\n", "known key and value types")
      rejects(path, "h = {a: 1}\nh.each_with_index\n", "requires a block")
      rejects(path, "h = {a: 1}\nh.each_with_index { |(key, value, extra), index| puts key }\n", "expected (key, value) destructuring")
      rejects(path, "h = {a: 1}\nh.each_with_index { |key, value, index| puts key }\n", "at most two simple parameters")
      rejects(path, "puts [{a: 1}].join(',')\n", "supported scalar, optional, or nested values")
      rejects(path, "puts [1, 2].join(7)\n", "Expected String for join separator")

      File.write(path, "h = {a: 1}\nh.each_with_index { |(key, value), index| h[:b] = 2 }\n")
      _, ruby_error, ruby_status = Open3.capture3(RbConfig.ruby, path)
      _, native_error, native_status = Open3.capture3(*CLI, "run", path)
      raise "CRuby accepted insertion during iteration" if ruby_status.success? || !ruby_error.include?("can't add a new key")
      raise "native accepted insertion during iteration" if native_status.success? || !native_error.include?("cannot add a new key during hash iteration")

      compiler = RustyRuby::ReplCompiler.new(File.join(directory, "session.rb"))
      compiler.commit(compiler.prepare("hash = {a: 1, b: 2}\n"))
      compiler.commit(compiler.prepare("numbers = [1, 2]\n"))
      raise "Hash completion missing" unless compiler.completion.candidates("hash.each_w") == ["hash.each_with_index"]
      raise "Array join completion missing" unless compiler.completion.candidates("numbers.j") == ["numbers.join"]
      cell = compiler.prepare('returned = hash.each_with_index { |(key, value), index| puts "#{index}:#{key}=#{value}" }' + "\n")
      raise "REPL Hash result type missing" unless cell.local_types[:returned].is_a?(Array) && cell.local_types[:returned].first == :shared
      compiler.commit(cell)
      cell = compiler.prepare("numbers.join(',')\n")
      raise "REPL numeric join missing" unless cell.rust.include?("r2r_values.iter()")
    end
    puts "CRuby Hash iteration/join parity, mutation guard, diagnostics, and REPL compiler passed."
  end
end

HashIterationJoinVerification.run
