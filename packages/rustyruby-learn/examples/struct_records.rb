Agent = Struct.new(:name, :role)

driver = Agent.new("Rusty", "Driver")
scout = Agent.new("Linus", "Scout")

puts "#{driver.name} is the #{driver.role}"
puts "#{scout.name} is the #{scout.role}"
