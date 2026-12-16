require "rbconfig"
require_relative "resource"

abort "Usage: ruby #{$PROGRAM_NAME} [--check]" unless [[], ["--check"]].include?(ARGV)
check = ARGV == ["--check"]
desktop = File.expand_path("../gpui_roster", __dir__)
topcoat = File.expand_path("../../packages/rustyruby-topcoat/script/roster_contract.rb", __dir__)
resource = CrewRoster::RESOURCE
stale = []
{"schema.rb" => resource.schema_rb, "sample_crew.csv" => resource.csv}.each do |name, content|
  path = File.join(desktop, name)
  abort "Refusing to write through a symlink: #{path}" if File.symlink?(path)
  next if File.file?(path) && File.binread(path) == content.b
  if check
    stale << name
  else
    File.binwrite(path, content)
  end
end
abort "Out of date: #{stale.join(', ')}. Run ruby examples/crew_roster/sync.rb" unless stale.empty?

# Each portable example stays runnable outside this checkout.
system(RbConfig.ruby, File.join(desktop, "sync_ratcn.rb"), *ARGV, exception: true)
system(RbConfig.ruby, topcoat, *(check ? [] : ["--write"]), exception: true)
puts "Crew roster #{check ? 'checked' : 'generated'} for GPUI, Ratcn and Topcoat."
