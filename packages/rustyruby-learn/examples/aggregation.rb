# The crew needs enough weight and every key before opening the vault.
weights = [12, 9, 14]
keys = ["north", "east", "west"]

puts "Load: #{weights.sum}"
puts "Heavy enough: #{weights.any? { |weight| weight >= 14 }}"
puts "All keys named: #{keys.all? { |key| key.length > 0 }}"
puts "Missing weight entries: #{weights.count { |weight| weight.zero? }}"
