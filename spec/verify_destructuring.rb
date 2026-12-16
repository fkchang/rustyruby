require "open3"
require "rbconfig"
require "tmpdir"
require_relative "../lib/rustyruby/commands"
require_relative "../lib/rustyruby/repl_compiler"

ruby = RbConfig.ruby
cli = [ruby, File.expand_path("../bin/rustyrb", __dir__)]

Dir.mktmpdir("rustyruby-destructuring-") do |directory|
  source = File.join(directory, "multiple_assignment.rb")
  File.write(source, <<~'SOURCE')
    pilot, scout, hours = "Grace", "Ada", 42
    pilot, scout = scout, pilot
    puts "#{pilot}:#{scout}:#{hours}"

    def trace(value)
      puts "evaluated #{value}"
      value
    end

    first, second = trace(1), trace(2), trace(3)
    puts "#{first}:#{second}"
    counter = 0
    counter, value = (counter += 1), counter
    puts "#{counter}:#{value}"

    (left, (inner, missing)), right = [10, ["deep"]], true
    p left
    p inner
    p missing
    p right
    one, two, three = [1, "two"]
    p one
    p two
    p three
    scalar, absent = 7
    p scalar
    p absent
    *empty = []
    p empty
    only, = [15, 16]
    p only

    beginning, *middle, finish = 1, 2, 3, 4
    p beginning
    p middle
    p finish
    first_short, *short_middle, last_short, short_missing = 1, 2
    p first_short
    p short_middle
    p last_short
    p short_missing
    first_ignored, *, last_ignored = 1, 2, 3, 4
    p first_ignored
    p last_ignored

    route = ["Lobby", "Gallery", "Terrace", "Vault"]
    entrance, *stops, destination = route
    stops << "Roof"
    p entrance
    p stops
    p destination
    p route
    short = route.take(2)
    before, after, *no_middle, remainder, past_end = short
    p before
    p after
    p no_middle
    p remainder
    p past_end
    before_short, *also_empty, first_right, second_right = short
    p before_short
    p also_empty
    p first_right
    p second_right
    dynamic_first, *, dynamic_last = route
    p dynamic_first
    p dynamic_last
    *copy = route
    copy << "Roof"
    p route
    p copy

    values = [[1, 2], [3]]
    (first_nested, second_nested), (third_nested, nested_missing) = values
    p first_nested
    p second_nested
    p third_nested
    p nested_missing
    (*first_slice), (*second_slice), (*missing_slice) = values
    p first_slice
    p second_slice
    p missing_slice

    optional_values = [1, nil, 3]
    present, nil_value, another, absent_value = optional_values
    p present
    p nil_value
    p another
    p absent_value
    nothing = [nil]
    nil_item, missing_item = nothing
    p nil_item
    p missing_item

    original = [7, 8]
    same, ignored = original, 0
    same << 9
    p original
    p same
    opposite = [5]
    original, opposite = opposite, original
    opposite << 10
    p original
    p opposite
    p same
    alias_again, different_ignored = same.push(11), 0
    alias_again << 12
    p alias_again
    p same
    p opposite
    (old_item, *, new_item), mutation = same, same.push(13)
    p old_item
    p new_item
    p mutation

    def swap_strings(a, b)
      a, b = b, a
      "#{a}, #{b}"
    end
    puts swap_strings("first", "second")

    def single(source)
      first, *rest = source
      p first
      p rest
    end
    single([9, 10])
  SOURCE

  ruby_output, ruby_error, ruby_status = Open3.capture3(ruby, source)
  output, error, status = Open3.capture3(*cli, "run", source)
  raise "multiple assignment parity failed\nNative:\n#{output}\n#{error}\nCRuby:\n#{ruby_output}\n#{ruby_error}" unless
    status.success? && ruby_status.success? && output == ruby_output && error == ruby_error

  File.write(source, "repeated, repeated = 1, 2\np repeated\n")
  output, error, status = Open3.capture3(*cli, "run", source)
  raise "repeated target must retain the last value: #{error}" unless status.success? && output == "2\n"

  File.write(source, <<~'SOURCE')
    require "open3"
    output, status = Open3.capture2("printf", "%s", "hello")
    puts output
    p status.success?
  SOURCE
  output, error, status = Open3.capture3(*cli, "run", source)
  raise "Open3.capture2 specialization regressed: #{error}" unless status.success? && output == "hello\ntrue\n" && error.empty?

  diagnostics = {
    "count = 1\ncount, rest = true, 2" => ["Expected Integer for local count, received Boolean", 2],
    "values = [1]\nvalues[0], spare = 2, 3" => ["multiple assignment supports only local variable targets", 2],
    "values = [1]\nfirst, last = *values" => ["right-hand splats in multiple assignment are unsupported", 2],
    "first, *rest = 1, 2, 'mixed'" => ["multiple assignment Array element", 1],
  }
  diagnostics.each do |input, (message, line)|
    File.write(source, input)
    _, error, status = Open3.capture3(*cli, "emit", source)
    raise "wrong diagnostic for #{input.inspect}: #{error}" unless
      !status.success? && error.include?(message) && error.include?("#{source}:#{line}:")
  end

  compiler = RustyRuby::ReplCompiler.new(File.join(directory, "session.rb"))
  compiler.commit(compiler.prepare("previous = 42"))
  submission = compiler.prepare('_, kept = puts("evaluated"), _')
  raise "REPL destructuring discarded a binding or shadowed the last result" unless
    submission.local_types[:kept] == :int && !submission.local_types.key?(:_) &&
      submission.source.include?('"evaluated"')
end

puts "Multiple assignment, evaluation order, destructuring, aliases, and diagnostics passed."
