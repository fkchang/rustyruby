scores = [72, 91, 85]

puts "Total: #{scores.sum}"
puts "Passing: #{scores.count { |score| score >= 80 }}"
puts "Any excellent: #{scores.any? { |score| score >= 90 }}"
puts "All positive: #{scores.all? { |score| score.positive? }}"
puts "None zero: #{scores.none? { |score| score.zero? }}"
