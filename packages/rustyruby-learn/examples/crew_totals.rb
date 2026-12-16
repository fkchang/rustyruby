Shift = Data.define(:name, :department, :hours)
shifts = [
  Shift.new("Ada", "Engineering", 12),
  Shift.new("Grace", "Operations", 45),
  Shift.new("Matz", "Design", 7),
  Shift.new("Nora", "Operations", 42)
]

teams = shifts.group_by(&:department)
totals = teams.transform_values do |team|
  team.sum(&:hours)
end
totals.each { |department, hours| puts "#{department}: #{hours}" }

busiest = shifts.max_by(&:hours)
puts "Longest shift: #{busiest&.name}"
names = teams.values.flat_map { |team| team.map(&:name) }
puts "Roll call by department: #{names.join(", ")}"
