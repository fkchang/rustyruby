def first_at_least(values, minimum)
  values.find { |value| value >= minimum }
end

scores = ARGV.map { |arg| Integer(arg) }
puts(first_at_least(scores, 80) || "No qualifying score")
