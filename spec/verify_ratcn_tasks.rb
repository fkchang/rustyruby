require_relative "verify_ratcn_roster"
require_relative "../examples/project_manager/resource"

module RatcnTasksChecks
  STORE = "gems/crew_roster_store"
  ASSETS = ["Gemfile", "Gemfile.lock", "rustyruby-locks", "#{STORE}/crew_roster_store.gemspec",
    *%w[features.json roster.rb roster.rs].map { |file| "#{STORE}/rustyruby/#{file}" }].freeze

  def self.build_app(roster, app)
    ASSETS.each do |asset|
      destination = File.join(app, asset)
      FileUtils.mkdir_p(File.dirname(destination))
      FileUtils.cp_r(File.join(roster, asset), destination)
    end
    CrewRosterRatcn.render(ProjectManager::RESOURCE).each do |name, data|
      File.binwrite(File.join(app, name), data)
    end
  end

  def self.verify
    verify_display_fallback
    Dir.mktmpdir("rustyruby-ratcn-tasks-") do |root|
      roster, environment, bin = RatcnRosterChecks.stage(root)
      app = File.join(root, "tasks")
      build_app(roster, app)
      RatcnPackageChecks.run(environment, app, RbConfig.ruby, File.join(bin, "bundle"), "check")
      emitted = RatcnPackageChecks.run(environment, app, RbConfig.ruby, File.join(bin, "bundle"), "exec",
        RbConfig.ruby, File.join(bin, "rustyrb"), "emit", "app.rb")
      raise "compiled task app references checkout" if emitted.include?(RatcnPackageChecks::ROOT)
      native = RatcnPackageChecks.build_native(root, app, environment, "app.rb")
      verify_pty(native, root)
      retain(native, app)
    end
  end

  def self.verify_display_fallback
    resource = CrewRoster::Resource.new("WorkItem", table: "work_items") do
      actions :read, :delete, confirm: [:delete]
      field :title, :string
      field :name, :string
      seed title: "Working title", name: "Canonical name"
    end
    minimal = Object.new
    %i[model table fields actions confirm? sql_for schema_rb csv].each do |method|
      minimal.define_singleton_method(method) { |*args| resource.public_send(method, *args) }
    end
    source = CrewRosterRatcn.render(minimal).fetch("app.rb")
    unless source.include?('Delete #{saved_name} (ID #{active})?') && !source.match?(/report_text|overtime/)
      raise "minimal resource should prefer name and omit reports and computed fields"
    end
  end

  def self.verify_pty(native, root)
    database = File.join(root, "project manager.sqlite")
    RatcnRosterChecks.seed(native, database)
    first = ProjectManager::RESOURCE.rows.first
    title = first.fetch(:title)
    original_priority = first.fetch(:priority)
    RatcnRosterChecks.terminal(native, "--database", database, rows: 28, columns: 110) do |app|
      app.await("declared Project Manager layout") do |screen, _|
        screen.include?("Project Manager") && screen.include?("Search tasks") && screen.include?("-- Work --") &&
          screen.include?("-- Tracking --") && screen.include?(title) && !screen.include?("Shift report") &&
          screen.lines.any? { |line| line.match?(/\ATitle +Project +Assignee +Status +Priority\s*$/) }
      end
      app.key("\e[B\r" + "\t" * 6)
      app.await("task title and priority are editable") do |screen, _|
        screen.include?("Editing 1: #{title}") && screen.lines.map(&:strip).include?(original_priority.to_s)
      end
      RatcnRosterChecks.replace_field(app, original_priority.to_s, "-1")
      app.key("\t\r")
      app.await("negative priority is rejected with draft preserved") do |screen, _|
        screen.include?("Priority must be a nonnegative whole number") && screen.lines.map(&:strip).include?("-1")
      end
      raise "invalid priority reached SQLite" unless priority(database) == original_priority

      app.key("\e[Z")
      RatcnRosterChecks.replace_field(app, "-1", "7")
      app.key("\t\r")
      app.await("valid priority was saved") { |screen, _| screen.include?("Saved 1: #{title}") }
      raise "updated priority did not persist" unless priority(database) == 7

      app.key("\e[Z" * 5)
      RatcnRosterChecks.replace_field(app, title, "")
      app.key("\t" * 5 + "\r")
      app.await("blank title is rejected") { |screen, _| screen.include?("Title is required") }
      app.key("\t\r")
      app.await("revert restores saved task title") { |screen, _| screen.include?("Draft reverted") }

      RatcnPackageChecks.click(app, "Delete task")
      app.await("delete confirmation names the task title and ID") do |screen, _|
        screen.include?("Delete task?") && screen.include?("Delete #{title} (ID 1)?")
      end
      app.key("\r")
      app.await("cancel preserves the task") { |screen, _| screen.include?("Deletion cancelled") }
      raise "cancelled deletion changed SQLite" unless priority(database) == 7

      RatcnPackageChecks.click(app, "New task")
      app.await("new task draft") { |screen, _| screen.include?("Creating task") }
      app.key("\e[Z" * 7 + "Portable build\tRelease\tNora\tOpen\t8\t\r")
      app.await("new task is saved with the title") { |screen, _| screen.include?("Created 4: Portable build") }
      RatcnPackageChecks.finish_mouse_pty(app)
    end

    RatcnRosterChecks.terminal(native, "--database", database, rows: 28, columns: 110) do |app|
      app.await("saved task data survives a fresh launch") do |screen, _|
        screen.lines.any? { |line| line.match?(/#{Regexp.escape(title)}.*Release.*Grace.*7/) } &&
          screen.include?("Portable build")
      end
      app.key("\e[B\r")
      app.await("reopened task selected") { |screen, _| screen.include?("Editing 1: #{title}") }
      RatcnPackageChecks.click(app, "Delete task")
      app.await("reopened title is the delete target") { |screen, _| screen.include?("Delete #{title} (ID 1)?") }
      app.key("\t\r")
      app.await("confirmed deletion removes the task") { |screen, _| screen.include?("Deleted 1: #{title}") }
      RatcnPackageChecks.finish_mouse_pty(app)
    end
    raise "confirmed deletion did not persist" unless priority(database).nil?
    puts "Installed Ratcn Project Manager passed priority and title validation, save, create, reopen and title-based delete confirmation."
  end

  def self.priority(database)
    RatcnRosterChecks.sql(database, "SELECT priority FROM tasks WHERE id = 1").dig(0, 0)
  end

  def self.retain(native, app)
    RatcnPackageChecks.retain_binary(native, ENV["R2R_RATCN_TASK_BINARY"])
    destination = ENV["R2R_RATCN_TASK_APP"]
    return unless destination

    FileUtils.mkdir_p(destination)
    FileUtils.cp_r(File.join(app, "."), destination)
    puts "Verified generated application: #{File.expand_path(destination)}"
  end
end

RatcnTasksChecks.verify if $PROGRAM_NAME == __FILE__
