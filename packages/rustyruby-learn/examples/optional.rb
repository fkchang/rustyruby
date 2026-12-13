# A missing code, a false alarm, and a zero count are three different values.
flags = {"alarm" => false}
counts = {"guards" => 0}
alarm = flags["alarm"]
guards = counts["guards"]
code = counts["code"]

puts "Alarm recorded: #{!alarm.nil?}"
puts "Alarm sounding: #{alarm}"
puts "Guard count recorded: #{!guards.nil?}"
puts "Zero is truthy: #{guards ? true : false}"
puts "Code missing: #{code.nil?}"
