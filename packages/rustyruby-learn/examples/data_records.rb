Badge = Data.define(:name, :role, :level) do
  def initialize(name:, role: "Crew", level: 1)
    super(name: name.strip, role: role, level: level)
  end

  def to_s = "#{name} (#{role}, level #{level})"

  def promoted = with(level: level + 1)
end

Vault = Data.define(:number, :keeper, :backup)

rusty = Badge.new("  Rusty ", "Driver", 3)
linus = Badge.new(name: "Linus")
basher = Badge["Basher", "Demolition"]

puts rusty
puts linus
p basher
p Badge.members

senior = linus.promoted
puts senior
puts linus
puts rusty.with(role: "Lead", level: 5)

p linus == Badge.new("Linus")
p linus == senior

posts = {rusty => "van", linus => "lobby"}
puts posts[Badge.new("Rusty", "Driver", 3)]
p [linus, Badge.new("Linus"), senior].uniq.length

main = Vault.new(7, rusty, nil)
spare = Vault.new(number: 9, keeper: basher, backup: linus)
puts "Vault #{spare.number}: #{spare.keeper.name}, backup #{spare.backup.name}"
p main.backup.nil?
p main
