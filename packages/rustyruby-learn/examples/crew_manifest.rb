routes = [[7, 12], [21]]
vaults = routes.flatten
crew = ["Rusty", "Linus"]

puts "Vaults: #{vaults.join(" -> ")}"
# The last vault still needs a lookout.
p vaults.zip(crew)

checkpoints = {"Lobby" => 7, "Gallery" => 12, "Roof" => 21}
checkpoints.each_with_index do |(place, vault), index|
  puts "#{index + 1}. #{place} / vault #{vault}"
end
