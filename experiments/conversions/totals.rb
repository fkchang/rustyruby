require_relative "data"

scores = []
rows = read_scores.select { |row| qualifies?(row.value) }
rows.each_with_index do |row, index|
  scores << row.value
  puts "#{index + 1}. #{row.name}"
end
puts "Total: #{scores.sum}"
