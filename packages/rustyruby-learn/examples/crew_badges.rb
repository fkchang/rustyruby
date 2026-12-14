names = [" Rusty ", "", "Linus", " Danny", "Basher "]
badges = names.map(&:strip).reject(&:empty?).map(&:upcase)

index = 0
loop do
  break if index >= badges.length
  role = case index
  when 0
    "Lead"
  when 1..2
    "Crew"
  else
    "Reserve"
  end
  puts "#{role}: #{badges.fetch(index)}"
  index += 1
end
