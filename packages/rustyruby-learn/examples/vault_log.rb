# Vault log: night shift
source = File.join(__dir__, "vault_log.rb")
files = Dir.glob(File.join(__dir__, "vault_log*.rb"))
if File.exist?(source)
  lines = File.readlines(source, chomp: true)
  puts lines.fetch(0).delete_prefix("# ")
  puts "Matching logs: #{files.length}"
end

destination = ARGV.fetch(0, "")
if destination.empty?
  print "Lookout: "
  name = gets.to_s.chomp
  puts name.empty? ? "unassigned" : name
else
  # Only write when the CLI caller supplies a destination.
  bytes = File.write(destination, "Night shift started\n")
  puts "Wrote #{bytes} bytes"
end
