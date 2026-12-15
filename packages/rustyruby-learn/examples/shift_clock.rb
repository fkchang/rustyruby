require "date"

start = Time.now
deadline = start + 90
puts "Seconds left: #{deadline - start}"

shift = Date.new(2024, 2, 28)
puts "Next shift: #{(shift + 1).to_s}"
puts "Two shifts later: #{(shift + 2).to_s}"
