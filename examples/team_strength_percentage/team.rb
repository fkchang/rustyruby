require_relative "lib/team"

def read_answer
  line = STDIN.gets.to_s
  if line.empty?
    warn "Unexpected end of input"
    exit 1
  end
  line.chomp
end

members = File.read("team_members.csv").lines.map { |line| line.chomp }
time_off = Hash.new(0.0)

puts "Enter the name of the team member taking time off (or 'done' to finish):"
name = read_answer
while name != "done"
  puts "Enter the number of days off for #{name}:"
  time_off[name] = read_answer.to_f
  puts "Enter the name of the next team member taking time off (or 'done' to finish):"
  name = read_answer
end

puts "Enter the number of holiday days off:"
holidays = read_answer.to_f
team = Team.new(members, time_off, holidays)
team.report.each { |line| puts line }
