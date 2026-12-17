require "tmpdir"
require "open3"
require "rbconfig"
require_relative "../lib/rustyruby/commands"
require_relative "../lib/rustyruby/repl_compiler"

Dir.mktmpdir("rustyruby-diagnostics-") do |directory|
  compiler = RustyRuby::ReplCompiler.new(File.join(directory, "session.rb"))
  commit = ->(input) { compiler.commit(compiler.prepare(input)) }
  reject = ->(input, *expected) do
    begin
      compiler.prepare(input)
      raise "accepted invalid input: #{input}"
    rescue RustyRuby::Unsupported => error
      expected.each { |text| raise "missing #{text.inspect}:\n#{error.message}" unless error.message.include?(text) }
      raise "leaked generated local: #{error.message}" if error.message.include?("__r2r_repl_result_")
      error.message
    end
  end
  commit.call("names = Hash.of(Symbol, String).new\n")
  reject.call("\nnames[:alice] = 42\n", "session:2 (submission 2)", "Type mismatch", "Expected String for hash value, received Integer", "2 | names[:alice] = 42")
  reject.call('names[:alice] = [1]', "Expected String for hash value, received Array<Integer>")
  reject.call('names[1] = "Alice"', "Expected Symbol for hash key, received Integer")
  reject.call('names = 1', "Expected Hash.of(Symbol, String) for local names, received Integer")
  reject.call("puts 'héllo'\nvalue = )\n", "session:2 (submission 2)", "Syntax error", "2 | value = )")
  reject.call("case 1\nwhen 1\n  2\nend", "Unsupported feature", "case expression requires else", "1 | case 1")
  reject.call("empty = {}", "Type mismatch", "Cannot infer collection empty", "Hash.of(KeyType, ValueType).new", "1 | empty = {}")
  commit.call("count = 12\n")
  reject.call("if count\n  puts 'yes'\nend\n", "session:1 (submission 3)", "Condition must be Boolean; received Integer", "count != 0", "1 | if count")
  reject.call("while count\n  puts count\nend\n", "Condition must be Boolean; received Integer")
  commit.call("def broken(x)\n  x + \"bad\"\nend\n")
  reject.call("broken(1)", "session:2 (submission 3)", "Triggered while checking submission 4", '2 |   x + "bad"', "Integer and String")
  reject.call("[\n  1,\n  2\n].each do |x|\n  puts x + \"bad\"\nend\n", "session:5 (submission 4)", '5 |   puts x + "bad"')
  reject.call("[\n  1,\n  2\n].each { |x, y| puts x }\n", "session:4 (submission 4)", "4 | ].each")
  commit.call("values = [1, 2]\n")
  reject.call("values <<\n  \"bad\"\n", "session:2 (submission 5)", "Expected Integer for array element, received String", '2 |   "bad"')
  reject.call('_ << "bad"', "1 | _ <<", "Expected Integer for array element")
  # A valid multiline receiver rewrite must not shift later historical locations.
  commit.call("[\n  1, 2\n].each { |value| puts value }\n")
  commit.call("def another(x)\n  x + false\nend\n")
  reject.call("another(2)", "session:2 (submission 6)", "Triggered while checking submission 7", "2 |   x + false")
  commit.call("names\n")
  reject.call("puts \"é\"\n_.fetch(:alice) + 1\n", "session:2 (submission 8)", "String and Integer", "2 | _.fetch(:alice) + 1")
  commit.call("counts = Hash.of(Symbol, Integer).new\n")
  # As in Ruby, a call on a value that may be nil fails only if it is nil when it runs.
  checked = ->(input, method) do
    rust = compiler.prepare(input).rust
    raise "no run-time nil check for #{input}:\n#{rust}" unless rust.include?("undefined method '#{method}' for nil")
  end
  checked.call("counts[:missing] + 1", "+")
  commit.call("nested = {a: {x: 1}}\n")
  reject.call("nested[:a][:x] = 2", "Missing-value check", "Optional<Hash.of(Symbol, Integer)>")
  commit.call('text = "hello"')
  reject.call("text.capitalize", "Unsupported feature", "unsupported call capitalize for String")

  checked.call("names[:missing].length", "length")
  commit.call("def increment(amount)\n  amount + 1\nend\nincrement(1)\n")
  reject.call("increment(\n  \"wrong\"\n)", "session:2", "argument amount to increment", "received String", '2 |   "wrong"')

  path = File.join(directory, "bad.rb")
  File.write(path, "h = Hash.of(Symbol, String).new\nh[:a] = 42\n")
  _, err, status = Open3.capture3(RbConfig.ruby, File.expand_path("../bin/rustyrb", __dir__), "run", path)
  raise "standalone type diagnostic failed: #{err}" unless !status.success? && err.include?("#{path}:2: Type mismatch") && err.include?("Expected String for hash value, received Integer")
end
puts "Diagnostics: original submission lines/excerpts, deferred helpers, Unicode/receiver rewrites, categories, types, optionals, and standalone paths passed."

if (engine = ENV["RUSTYRUBY_EVCXR"])
  input = <<~'SOURCE'
    names = Hash.of(Symbol, String).new
    names[:alice] = 42
    _
    names[:alice] = "Alice"
    names
    def broken(x)
      x + "bad"
    end
    broken(1)
    names.fetch(:alice)
    \quit
  SOURCE
  out, err, status = Open3.capture3(RbConfig.ruby, File.expand_path("../bin/rustyrb", __dir__), "repl", "--evcxr", engine, stdin_data: input)
  expected = "=> {}\n=> {}\n=> \"Alice\"\n=> {:alice => \"Alice\"}\n=> :broken\n=> \"Alice\"\n"
  raise "diagnostic session lost state: #{out}\n#{err}" unless status.success? && out == expected && !err.match?(/Native evaluation failed|Runtime error:/)
  ["session:1 (submission 2): Type mismatch", "Expected String for hash value, received Integer", "1 | names[:alice] = 42", "session:2 (submission 5)", "2 |   x + \"bad\"", "Triggered while checking submission 6"].each do |text|
    raise "missing live diagnostic #{text}: #{err}" unless err.include?(text)
  end
  puts "Live diagnostics: expected/actual types and earlier helper locations displayed; rejected submissions preserved values and _."
end
