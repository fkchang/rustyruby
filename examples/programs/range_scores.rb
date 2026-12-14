total = (1..100).select(&:even?).map { |n| n * n }.sum
puts "Sum of even squares: #{total}"

rounds = 1...5
p rounds.map { |n| n * n }
puts "Round total: #{rounds.sum}"

(5..1).step(-2) { |n| puts n }
