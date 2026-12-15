readings = {lobby: 0, roof: -3}
alarm = {lobby: false}

puts "Lobby: #{readings[:lobby]&.abs || 99}"
puts "Roof: #{readings[:roof]&.abs || 99}"
puts "Vault: #{readings[:vault]&.abs || 99}"
puts "Alarm reading: #{alarm[:lobby]&.to_s || "missing"}"
puts "Missing reading: #{alarm[:vault] == nil}"
