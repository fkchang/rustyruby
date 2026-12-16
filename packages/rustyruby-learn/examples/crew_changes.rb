hours = {"Grace" => 39, "Ada" => 12, "Matz" => 7}
roster = hours
hours.merge!({"Grace" => 6, "Nora" => 42}) do |name, current, extra|
  current + extra
end
hours.store("Ada", 40)
puts "Off shift: #{hours.delete("Matz")} hours"

roster.each do |name, total|
  puts "#{name}: #{total}"
end
hours.clear
puts "Remaining: #{roster.length}"
