defaults = {"Name" => " Ada ", "Role" => "Engineer", "Access" => "Vault"}
overrides = {"Name" => " Grace ", "Role" => "Captain", "Access" => nil}

settings = defaults.merge(overrides).transform_keys(&:downcase).compact
fields = settings.transform_values(&:strip)
badge = fields.slice("role", "name", "access")

puts badge.values.join(" · ")
puts "Original: #{defaults.fetch("Name").strip}"
