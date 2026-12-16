require "open3"
require "rbconfig"
require "tmpdir"
require_relative "../lib/rustyruby/commands"
require_relative "../lib/rustyruby/repl_compiler"

module ArrayMutationChecks
  CLI = [RbConfig.ruby, File.expand_path("../bin/rustyrb", __dir__)].freeze

  module_function

  def verify
    Dir.mktmpdir("rustyruby-array-mutations-") do |directory|
      path = File.join(directory, "main.rb")
      verify_parity(path)
      verify_diagnostics(path)
      verify_repl(File.join(directory, "session.rb"))
      verify_live_repl if ENV["RUSTYRUBY_EVCXR"]
    end
    puts "Array mutations matched CRuby, including aliasing, evaluation order, nil, and REPL types."
  end

  def verify_parity(path)
    File.write(path, <<~'RUBY')
      def number(label, value)
        puts label
        value
      end

      values = []
      alias_values = values.push(1, 2).unshift(3, 4)
      p values
      returned = alias_values.push(values.shift || 0).push(number("first", 5), number("second", 6))
      p returned
      p returned.pop
      p returned.shift
      p returned.delete_at(-2)
      p returned.delete_at(-9)
      p returned.delete_at(99)
      p returned.pop(1)
      p returned.shift(20)
      p returned.pop(0)
      p returned.shift
      p values.pop

      flags = [false, nil, true, false]
      p flags.delete(false) { puts "wrong"; true }
      p flags.delete(nil) { puts "wrong"; false }
      p flags.delete(false) { flags.push(false); false }
      p flags
      p flags.delete_at(-1)
      p flags.delete_at(-1)
      p flags.pop
      p flags[2] = false
      p flags
      p flags[-2] = true
      p flags[-1] = nil
      p flags

      original = [10]
      retained = original.push(if true
        original = [20]
        original[0] || 0
      else
        0
      end)
      p original
      p retained
      p (retained[number("index", 0)] = number("replacement", 30))
      p retained[-1] = 40
      p retained[2] = 50
      puts retained.push(60), retained.push(70)
      cleared = retained.clear
      cleared.push(100)
      p retained

      from_then = 3.then { |value| values.push(value).push(4) }
      from_tap = from_then.push(5).tap { |array| array.unshift(2) }
      from_tap << 6
      p values
      p [].push(7, 8).unshift(6).pop(2)
      p [].unshift(nil, false).push(true)
      p [nil, nil].delete_at(-1)
      p [nil].delete(nil)
      p [1].delete(nil)
      p [].pop
      p [].shift(2)
      p [].delete_at(0)
      p [].delete(1) { 2 }

      lookup = [0, 42, 43]
      p lookup[lookup.shift || 0]
      p lookup.fetch(0, lookup.shift || 0)
    RUBY
    expected, error, status = Open3.capture3(RbConfig.ruby, path)
    raise "CRuby fixture failed: #{error}" unless status.success?
    actual, error, status = Open3.capture3(*CLI, "run", path)
    raise "native output #{actual.inspect} vs #{expected.inspect}\n#{error}" unless status.success? && actual == expected
  end

  def verify_diagnostics(path)
    {
      'items = [1]; items.push("x")' => 'array element',
      'items = [1]; items.pop(1, 2)' => 'at most one Integer count',
      'items = [1]; items.shift(false)' => 'Array#shift count',
      'items = [1]; items[0, 1] = 2' => 'slice assignment is unsupported',
      'items = [1]; items[0..1] = 2' => 'array index',
      'items = []; items.push(items)' => 'cannot store an Array in itself',
      'items = [1]; items.delete(2) { |arg| arg }' => 'at most 0 simple block parameters',
      'def append(items); items.push(2); end; append([1])' => 'cannot mutate a borrowed Array',
      'class Queue; attr_accessor :items; def initialize; @items = [1]; end; end; Queue.new.items.push(2)' =>
        'cannot preserve the identity of this Array receiver',
      'class Queue; attr_accessor :items; def initialize; @items = [1]; end; def clear; @items.clear; end; end; Queue.new.clear' =>
        'cannot preserve the identity of this Array receiver'
    }.each do |source, expected|
      File.write(path, source + "\n")
      begin
        RustyRuby::Application.new(path).compile
        raise "accepted #{source}"
      rescue RustyRuby::Unsupported => problem
        raise "wrong diagnostic for #{source}: #{problem.message}" unless problem.message.include?(expected)
      end
    end

    {
      'items = [1]; items[2] = 4' => 'array assignment would leave a nil gap',
      'items = [1]; items[-2] = 4' => 'array index outside checked bounds',
      'items = [1]; items.shift(-1)' => 'negative array size'
    }.each do |source, expected|
      File.write(path, source + "\n")
      _, error, status = Open3.capture3(*CLI, "run", path)
      raise "wrong runtime diagnostic for #{source}: #{error}" if status.success? || !error.include?(expected)
    end
  end

  def verify_repl(path)
    compiler = RustyRuby::ReplCompiler.new(path)
    compiler.commit(compiler.prepare("values = [false, nil, true]"))
    receiver = [:shared, [:vec, [:option, :bool]]]
    {
      'values.push(nil).unshift(false)' => receiver,
      'values.pop' => [:option, :bool],
      'values.shift(1)' => receiver,
      'values.delete(false) { true }' => [:option, :bool],
      'values.delete_at(-2)' => [:option, :bool],
      'values[-1] = false' => :bool,
      'values.clear' => receiver
    }.each do |source, expected|
      cell = compiler.prepare(source)
      type = cell.local_types[cell.result_name]
      raise "wrong type for #{source}: #{type.inspect}" unless type == expected
      compiler.commit(cell)
    end
  end

  def verify_live_repl
    input = <<~'RUBY'
      values = []
      values = []; values.push(false, nil)
      alias_values = values.unshift(true).push(false)
      _.delete(false)
      _.nil?
      alias_values[-1] = false
      values.shift(1)
      values.delete_at(-1)
      values.pop
      values.pop
      values.clear
      alias_values
      \quit
    RUBY
    expected = <<~'OUTPUT'
      => [false, nil]
      => [true, false, nil, false]
      => false
      => false
      => false
      => [true]
      => false
      => nil
      => nil
      => []
      => []
    OUTPUT
    out, error, status = Open3.capture3(*CLI, "repl", "--evcxr", ENV.fetch("RUSTYRUBY_EVCXR"), stdin_data: input)
    raise "live REPL mismatch:\n#{out}\n#{error}" unless status.success? && out == expected
    raise "missing empty Array diagnostic:\n#{error}" unless error.include?('create and populate it in one submission')
  end
end

ArrayMutationChecks.verify
