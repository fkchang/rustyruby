pilot, scout, hours = "Grace", "Ada", 42
puts "#{pilot} has logged #{hours} hours"

pilot, scout = scout, pilot
puts "New pilot: #{pilot}"
puts "New scout: #{scout}"

route = ["Lobby", "Gallery", "Terrace", "Vault"]
entrance, *stops, destination = route
puts "Enter: #{entrance}"
puts "Checkpoints: #{stops.join(", ")}"
puts "Meet at: #{destination}"
