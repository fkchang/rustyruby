require "set"

guests = Set.new(["Rusty", "Danny", "Rusty"])
guests.add("Linus")
guests.delete("Danny")

puts "On the list: #{guests.to_a.join(", ")}"
puts "Rusty invited: #{guests.include?("Rusty")}"
puts "Guest count: #{guests.size}"
