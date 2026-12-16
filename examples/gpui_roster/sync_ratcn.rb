require_relative "../crew_roster/resource"
require_relative "gpui_generator"
require_relative "ratcn_generator"

module CrewRosterSync
  def self.sync(canonical:, portable:, check: false, resource: CrewRoster::RESOURCE)
    files = CrewRosterRatcn.render(resource).map { |name, data| [File.join(portable, name), data] }
    files << [File.join(canonical, "app.rb"), CrewRosterGPUI.render(resource)]
    files.filter_map do |path, expected|
      symlink = File.symlink?(path)
      next if !symlink && File.file?(path) && File.binread(path) == expected.b

      unless check
        File.unlink(path) if symlink
        File.binwrite(path, expected)
      end
      path
    end
  end
end

if $PROGRAM_NAME == __FILE__
  abort "Usage: ruby examples/gpui_roster/sync_ratcn.rb [--check]" unless [[], ["--check"]].include?(ARGV)
  check = ARGV == ["--check"]
  portable = File.expand_path("../ratcn_roster", __dir__)
  changed = CrewRosterSync.sync(canonical: __dir__, portable: portable, check: check)
  if check && !changed.empty?
    abort "Crew roster files need regeneration. Run ruby examples/gpui_roster/sync_ratcn.rb.\n#{changed.join("\n")}"
  end
  puts changed.empty? ? "Crew roster applications and portable fixtures match the resource." : "Updated #{changed.join(', ')}."
end
