target = 42
reading = 39
distance = (reading - target).abs
puts "Clicks away: #{distance}"
puts "In reach: #{distance.between?(0, 3)}"

turns = [-4, 3, 27]
p turns.map { |turn| turn.clamp(-10, 10) }

offset = -2.4
puts "Lower mark: #{offset.floor}"
puts "Upper mark: #{offset.ceil}"
