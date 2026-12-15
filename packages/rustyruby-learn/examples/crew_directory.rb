crew = {driver: {name: " Rusty "}, scout: {name: "Linus"}}

driver = crew.dig(:driver, :name)&.strip&.upcase
lookout = crew.dig(:lookout, :name)&.strip&.upcase

puts "Driver: #{driver || "Unassigned"}"
puts "Lookout: #{lookout || "Unassigned"}"
