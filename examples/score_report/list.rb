require_relative "data"
require_relative "rules"

qualifying(read_scores).each do |row|
  puts "#{row.name}: #{row.value} (#{classify(row.value)})"
end
