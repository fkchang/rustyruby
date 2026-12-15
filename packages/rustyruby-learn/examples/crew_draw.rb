# Change the seed to draw another crew. Reuse it to replay the draw.
rng = Random.new(11)
crew = ["Rusty", "Danny", "Linus", "Basher"]
lookouts = crew.sample(2, random: rng)
order = crew.shuffle(random: rng)
door = rng.rand(6) + 1

puts "Lookouts: #{lookouts.join(", ")}"
puts "Order: #{order.join(", ")}"
puts "Door: #{door}"
