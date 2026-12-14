label = "Vault_007_North_Wing"
number = "007 doors".to_i

puts label.sub("_", " ").gsub("_", "-")
puts "Crew".center(20, "=")
puts "Vault".ljust(12, ".") + number.to_s
puts "Open".ljust(12, ".") + false.to_s
puts [7, 12, 21].map(&:to_s).join(" / ")
