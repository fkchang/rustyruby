require "fileutils"
require_relative "../crew_roster/resource"
require_relative "gpui_generator"
require_relative "ratcn_generator"

module CrewRosterSync
  def self.sync(canonical:, portable:, check: false, resource: CrewRoster::RESOURCE)
    files = CrewRosterRatcn.render(resource).map { |name, data| [File.join(portable, name), data] }
    gpui_files = CrewRosterGPUI.files(resource)
    files.concat(gpui_files.map { |name, data| [File.join(canonical, name), data] })
    stale = stale_gpui_details(canonical, resource)
    changed = files.filter_map do |path, expected|
      symlink = File.symlink?(path)
      next if !symlink && File.file?(path) && File.binread(path) == expected.b

      unless check
        File.unlink(path) if symlink
        FileUtils.mkdir_p(File.dirname(path))
        File.binwrite(path, expected)
      end
      path
    end
    stale.each { |path| File.unlink(path) } unless check
    changed + stale
  end

  def self.stale_gpui_details(canonical, resource)
    directory = File.join(canonical, CrewRosterGPUI::DETAILS_DIR)
    raise ArgumentError, "Refusing to use symlinked roster details directory: #{directory}" if File.symlink?(directory)

    manifest = File.join(directory, "component.json")
    files = CrewRosterGPUI::DETAILS_FILES.map { |name| File.join(directory, name) }
    present = files.select { |path| File.exist?(path) || File.symlink?(path) }
    return [] if present.empty?

    unless generated_gpui_details?(manifest)
      return [] unless CrewRosterGPUI.details?(resource)
      raise ArgumentError, "Refusing to replace existing roster details in #{directory}"
    end
    present.each do |path|
      raise ArgumentError, "Refusing to replace nonregular file: #{path}" unless File.file?(path) && !File.symlink?(path)
    end
    CrewRosterGPUI.details?(resource) ? [] : present
  end

  def self.generated_gpui_details?(manifest)
    return false unless File.file?(manifest) && !File.symlink?(manifest)

    data = JSON.parse(File.read(manifest))
    data.is_a?(Hash) && data['generated_by'] == CrewRosterGPUI::GENERATED_BY
  rescue JSON::ParserError
    false
  end

  private_class_method :stale_gpui_details, :generated_gpui_details?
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
