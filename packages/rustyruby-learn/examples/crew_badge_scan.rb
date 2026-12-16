log = "Ada [ENG-012]  Grace [OPS-002]  Matz [DES-007]"
badges = log.scan(/[A-Z]{3}-[0-9]{3}/)

puts badges.join(", ")
puts "Operations on shift" if log.match?(/OPS-[0-9]+/)
puts "First badge at character #{log =~ /[A-Z]{3}-/}"
puts log.sub(/Ada/, "Ada Lovelace").gsub(/-[0-9]{3}/, "-***")
