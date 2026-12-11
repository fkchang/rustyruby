names = [" alice ", "BOB", " carol "]

clean = names.map { |name| name.strip.downcase }
selected = clean.select { |name| name.include?("a") }

message = "Selected: "
message += selected.join(", ")
puts message
