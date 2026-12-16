def visit_doors
  yield "Lobby", 1
  yield "Gallery", 2
  yield "Vault", 3
end

checked = 0
last = visit_doors do |door, number|
  checked += 1
  puts "Check #{number}: #{door}"
  door.upcase
end

puts "Checked: #{checked}"
puts "Last door: #{last}"
