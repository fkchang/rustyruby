crew = {driver: " Grace ", lookout: nil}
crew[:lookout] ||= "Linus"

driver = crew[:driver]
driver &&= driver.strip
driver && puts("Driver: #{driver}")

backup = crew[:backup]
backup ||= crew.fetch(:lookout) || "Unassigned"
puts "Standby: #{backup}"

hours = {driver: 0}
hours[:driver] ||= 8
puts "Hours: #{hours.fetch(:driver)}"
