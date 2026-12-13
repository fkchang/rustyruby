# Step 3: false means a quiet alarm; nil means no alarm reading.
flags = {"alarm" => false}
alarm = flags["alarm"]
puts "Alarm recorded: #{alarm.nil?}"
