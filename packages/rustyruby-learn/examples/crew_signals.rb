signal = ["ready", "Grace", "Ada", "Matz"]
case signal
in ["ready", lead, *team]
  puts "#{lead} leads #{team.join(" and ")}"
in ["hold", reason]
  puts "Waiting: #{reason}"
else
  puts "Unknown signal"
end

shift = {hours: 45, doors: 3}
status = case shift
in {hours:} if hours > 40
  "Overtime: #{hours - 40} hours"
in {hours: 0..40}
  "Regular shift"
else
  "Check hours"
end
puts status
