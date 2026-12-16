require "tmpdir"
require_relative "../lib/rustyruby/commands"
require_relative "../lib/rustyruby/repl_compiler"

Dir.mktmpdir("repl-patterns-") do |directory|
  compiler = RustyRuby::ReplCompiler.new(File.join(directory, "session.rb"))
  submit = lambda do |source|
    cell = compiler.prepare(source)
    compiler.commit(cell)
    cell
  end
  submit.call('pilot, (scout, count) = "Grace", ["Ada", 3]')
  raise "nested target missing from completion" unless compiler.completion.candidates("sco") == ["scout"]
  raise "wrong pilot type" unless compiler.completion.candidates("pilot.up") == ["pilot.upcase"]
  submit.call('pilot, scout = scout, pilot')
  submit.call('route = ["Lobby", "Gallery", "Vault"]')
  submit.call('entrance, *stops, destination = route')
  raise "no rest completion" unless compiler.completion.candidates("stops.j") == ["stops.join"]
  raise "typed optional missing" unless compiler.completion.candidates("entrance&.up") == ["entrance&.upcase"]
  raise "case expression should continue" unless compiler.incomplete?("case route\nin [head, *tail]\n")
  cell = submit.call(<<~'CODE')
    case route
    in ["Lobby", *middle, "Vault"] if middle.length > 0
      middle.join(", ")
    else
      "none"
    end
  CODE
  raise "case result missing" unless cell.local_types[cell.result_name] == :string
  submit.call('route in ["Lobby", _, *]')
  cell = submit.call('_')
  raise "wildcard changed previous result" unless cell.local_types[cell.result_name] == :bool
  submit.call('origin = "Lobby"')
  pinned = submit.call('route in [^origin, *]')
  raise "missing pinned comparison" unless pinned.local_types[pinned.result_name] == :bool
  submit.call('shift = {hours: 45, doors: 3}')
  cell = submit.call(<<~'CODE')
    case shift
    in {hours: 41.. => overtime, **others}
      overtime - 40
    else
      0
    end
  CODE
  raise "wrong pattern result" unless cell.local_types[cell.result_name] == :int
  raise "capture leaked" unless compiler.completion.candidates("overt").empty?
  begin
    compiler.prepare("pilot, invalid = 42, 3")
    raise "accepted a type change"
  rescue RustyRuby::Unsupported => error
    raise unless error.message.include?("local pilot")
  end
  raise "failed submission changed state" unless compiler.completion.candidates("invalid").empty?
  submit.call("pilot.upcase")
end

puts "REPL destructuring, pattern results, completion, wildcard and rejection recovery passed."
