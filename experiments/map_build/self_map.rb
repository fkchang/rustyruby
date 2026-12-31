# frozen_string_literal: true

require_relative "tasks"

def rustyrb(*arguments, input: "")
  out, err, status = Open3.capture3(RbConfig.ruby, Tasks::CLI, *arguments, stdin_data: input)
  abort err unless status.success?
  out
end

# The focused session's unmodified program consumes a TSV projection of its own map.
entry = File.join(__dir__, "index/main.rb")
map = JSON.parse(rustyrb("map", "--json", entry))
rows = map.fetch("methods").map do |method|
  [method.fetch("id"), method.fetch("file"), method.fetch("line"), method.fetch("callers").join(",")].join("\t")
end
input = (["-\t1"] + rows).join("\n") + "\n"
actual = rustyrb("run", entry, input: input)
expected = "display_row display.rb:7 1\nsource_location display.rb:3 1\n"
abort "unexpected index: #{actual.inspect}" unless actual == expected
print actual
