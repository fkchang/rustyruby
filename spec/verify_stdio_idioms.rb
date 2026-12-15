require "open3"
require "tmpdir"
require "rbconfig"
require_relative "../lib/rustyruby/commands"
require_relative "../lib/rustyruby/repl_compiler"

ruby = RbConfig.ruby
cli = [ruby, File.expand_path("../bin/rustyrb", __dir__)]
source = <<~'SOURCE'
  def mark(value)
    print "<", value, ">"
    value
  end
  print mark("A"), mark("B"), "\n"
  print "prompt> "
  first = gets
  print "first:", first
  second = STDIN.gets
  print "second:", second
  third = gets
  p [first, second, third]
  print nil, false, 2, [3, 4], "\n"
  p print("done")
SOURCE

Dir.mktmpdir("rustyruby-stdio-") do |directory|
  path = File.join(directory, "main.rb")
  File.write(path, source)
  ["one\ntwo\n", "one\n", ""].each do |input|
    expected, ruby_error, ruby_status = Open3.capture3(ruby, path, stdin_data: input)
    output, error, status = Open3.capture3(*cli, "run", path, stdin_data: input)
    raise "stdio parity failed for #{input.inspect}:\n#{output}\n#{error}\nCRuby:\n#{expected}\n#{ruby_error}" unless
      status.success? && ruby_status.success? && output.b == expected.b && error == ruby_error
  end

  compiler = RustyRuby::ReplCompiler.new(File.join(directory, "session.rb"))
  raise "print completion missing" unless compiler.completion.candidates("pri") == ["print"]
  cell = compiler.prepare('print("hello", 2)')
  raise "print REPL result was not nil" unless cell.local_types[cell.result_name] == :nil
  compiler.commit(cell)
  {
    'gets' => 'bare gets is unavailable in the REPL',
    'line = gets' => 'bare gets is unavailable in the REPL',
    'print' => 'print without arguments depends on $_',
    'print("x") { 1 }' => 'output does not take a block'
  }.each do |input, message|
    begin
      compiler.prepare(input)
      raise "accepted #{input}"
    rescue RustyRuby::Unsupported => problem
      raise "wrong REPL diagnostic for #{input}: #{problem.message}" unless problem.message.include?(message)
    end
  end
  {
    'p gets(1)' => 'gets accepts no arguments or block',
    'p STDIN.gets(1)' => 'gets accepts no arguments or block',
    'print()' => 'print without arguments depends on $_'
  }.each do |input, message|
    File.write(path, "#{input}\n")
    output, error, status = Open3.capture3(*cli, "run", path)
    raise "accepted #{input}: #{output} #{error}" if status.success? || !error.include?(message)
  end
  puts "print/gets matched CRuby for two lines, one line, and EOF; REPL types and diagnostics passed."
end
