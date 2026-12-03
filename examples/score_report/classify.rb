require_relative "rules"

ARGV.each do |argument|
  value = Integer(argument, 10, exception: false)
  if value.nil?
    warn "invalid score: #{argument}"
    next
  end
  puts classify(value)
end
