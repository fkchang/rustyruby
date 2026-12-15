require "json"

city = ENV.fetch("RUSTYRB_CREW_CITY", "Las Vegas")
note = {city: city, meeting: "Lobby", signal: "All clear"}
puts JSON.generate(note)
