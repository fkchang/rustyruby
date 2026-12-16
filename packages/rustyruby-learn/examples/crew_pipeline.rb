names = [" Grace ", "Ada", "Grace"]
roster = names.map(&:strip).uniq.tap do |crew|
  puts "Checked in: #{crew.length}"
  crew << "Matz"
end

roll_call = roster.then { |crew| crew.sort.join(", ") }
puts roll_call
puts "Original order: #{roster.join(", ")}"
