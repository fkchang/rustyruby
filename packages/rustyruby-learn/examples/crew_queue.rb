queue = ["Grace", "Ada"]
waiting = queue
queue.push("Matz", "Nora")
queue.unshift("Rusty")
queue[-1] = "Linus"

puts "First up: #{queue.shift}"
puts "Standby: #{queue.pop}"
queue.delete("Ada")
puts "Next: #{queue.delete_at(0)}"
puts "Still waiting: #{waiting.join(", ")}"
