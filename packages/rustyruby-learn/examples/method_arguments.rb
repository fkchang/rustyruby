def badge(name, role = "Crew", vault:, active: true)
  status = active ? "cleared" : "waiting"
  "#{name} / #{role} / vault #{vault} / #{status}"
end

puts badge("Rusty", vault: 7)
puts badge("Linus", "Scout", active: false, vault: 9)
