crew = ["Ada", "Grace", "Matz", "Nora", "Linus"]
batches = crew.each_slice(2)

puts "First pickup: #{batches.next.join(", ")}"
puts "Next pickup: #{batches.next.join(", ")}"
batches.rewind
puts "Back to: #{batches.next.join(", ")}"

# A new traversal starts with the first team, independent of next.
batches.with_index(1) do |team, number|
  puts "Pickup #{number}: #{team.join(", ")}"
end

hours = [12, 45, 7, 42]
puts "Back-to-back hours: #{hours.each_cons(2).map(&:sum).join(", ")}"
