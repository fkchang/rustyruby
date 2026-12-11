names = ["Alice", "Bob"]
names.each_with_index do |name, index|
  puts "#{index}: #{name}"
end

3.times do |index|
  puts "tick #{index}"
end

start = 2.upto(4) do |number|
  puts number
end
puts "started at #{start}"
