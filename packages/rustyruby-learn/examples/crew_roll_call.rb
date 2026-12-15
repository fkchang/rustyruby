crew = [
  {profile: {name: " Rusty "}},
  {cover: {name: "Mr. Brown"}},
  {profile: {name: " Linus "}}
]

names = crew.filter_map do |member|
  member.dig(:profile, :name)&.strip
end
puts "On the crew: #{names.uniq.sort.join(", ")}"

# A false reading means a door is closed. Only nil means no reading.
doors = [true, nil, false, nil]
p doors.compact
puts "Sensors: #{doors.length}"
doors.compact!
puts "Reporting: #{doors.length}"
