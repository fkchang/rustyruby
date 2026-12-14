crew = ["Rusty", "Linus", "Rusty", "Danny", "Basher"]
shifts = crew.tally
groups = crew.uniq.partition { |name| shifts.fetch(name) > 1 }
hours = shifts.values.reduce(0) { |total, count| total + count * 4 }
badges = crew.uniq.each_with_object({}) do |name, labels|
  labels[name] = name.upcase
end

puts "Total hours: #{hours}"
puts "Multiple shifts: #{groups.fetch(0).join(", ")}"
puts "One shift: #{groups.fetch(1).join(", ")}"
p badges
