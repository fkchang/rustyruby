require "json"

values = ["first", "second"]
index = 1
puts values.fetch(index)

text = "prefix::value::"
puts text.start_with?("prefix")
puts text.end_with?("::")
puts text.delete_prefix("prefix::").delete_suffix("::")
puts text.split("::", -1).length
puts "".split("::", -1).length
puts "12".chars.length
puts format("%.2f", 2.375)

data = JSON.parse('{"text":"hello","number":12,"items":[1,2],"none":null,"false":false}')
puts data.is_a?(Hash)
puts data.fetch("text").is_a?(String)
puts data.fetch("number").is_a?(Integer)
puts data.fetch("items").is_a?(Array)
puts data.fetch("false").is_a?(String)
puts data.fetch("none").nil?
puts data.key?("missing")
puts data.fetch("text").to_s
puts data.fetch("number").to_i
puts data.fetch("items").length
puts data.length
puts data.fetch("text").length

start_ms = Process.clock_gettime(Process::CLOCK_MONOTONIC, :millisecond)
end_ms = Process.clock_gettime(Process::CLOCK_MONOTONIC, :millisecond)
puts end_ms >= start_ms
