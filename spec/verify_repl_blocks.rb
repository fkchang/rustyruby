require "tmpdir"
require_relative "../lib/rustyruby/commands"
require_relative "../lib/rustyruby/repl_compiler"

Dir.mktmpdir("block-repl-") do |dir|
  compiler = RustyRuby::ReplCompiler.new(File.join(dir, "session.rb"))
  submit = lambda do |source, expected|
    cell = compiler.prepare(source)
    actual = cell.local_types.fetch(cell.result_name)
    raise "#{source}: expected #{expected}, got #{actual}" unless expected == actual
    compiler.commit(cell)
    cell
  end

  submit.call(<<~'CODE', :symbol)
    def twice(value)
      yield value
      yield value + 1
    end
  CODE
  submit.call("total = 0", :int)
  submit.call("twice(4) { |n| total += n }", :int)
  another = submit.call('twice(2) { |n| n.to_s }', :string)
  raise "block replayed a previous side effect" if another.rust.include?("v_total")
  raise "block parameter escaped" unless compiler.completion.candidates("n").empty?
  submit.call(<<~'CODE', :symbol)
    def greet(name, &format_name)
      if block_given?
        format_name.call(name.strip)
      else
        name
      end
    end
  CODE
  submit.call("def forward(name, &badge)\n  greet(name, &badge)\nend", :symbol)
  submit.call('prefix = "Guard"', :string)
  submit.call('forward(" Grace ") { |name| prefix + name.upcase }', :string)
  submit.call('greet("Ada")', :string)
  submit.call('greet("Liz", &:upcase)', :string)
  begin
    compiler.prepare("twice(9)")
    raise "called yield without a block"
  rescue RustyRuby::Unsupported => error
    raise unless error.message.include?("block")
  end
  submit.call("total", :int)
end
puts "REPL block specialization, forwarding, scope and rejection recovery passed."
