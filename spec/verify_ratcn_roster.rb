require_relative "verify_ratcn_package"
require_relative "../examples/gpui_roster/sync_ratcn"

module RatcnRosterChecks
  def self.stage(root)
    _, environment, bin = RatcnPackageChecks.stage(root)
    archive = File.join(root, "rustyruby-seaorm-0.1.0.gem")
    library = File.join(RatcnPackageChecks::ROOT, "packages/rustyruby-seaorm")
    RatcnPackageChecks.run({}, library, RbConfig.ruby, RatcnPackageChecks::GEM, "build", "rustyruby-seaorm.gemspec", "--output", archive)
    caches = [ENV["R2R_RATCN_GEM_CACHE"], *Gem.path.map { |path| File.join(path, "cache") }].compact
    csv = caches.map { |path| File.join(path, "csv-3.3.5.gem") }.find { |file| File.file?(file) }
    raise "missing cached CSV gem" unless csv
    RatcnPackageChecks.run(environment, root, RbConfig.ruby, RatcnPackageChecks::GEM, "install", "--local", "--no-document", archive, csv)
    app = File.join(root, "roster")
    FileUtils.mkdir_p(app)
    FileUtils.cp_r(File.join(RatcnPackageChecks::ROOT, "examples/ratcn_roster/."), app)
    [app, environment, bin]
  end

  def self.verify
    Dir.mktmpdir("rustyruby-ratcn-roster-") do |root|
      app, environment, bin = stage(root)
      verify_generated_files(app, root, environment)
      RatcnPackageChecks.run(environment, app, RbConfig.ruby, File.join(bin, "bundle"), "check")
      emitted = RatcnPackageChecks.run(environment, app, RbConfig.ruby, File.join(bin, "bundle"), "exec",
        RbConfig.ruby, File.join(bin, "rustyrb"), "emit", "app.rb")
      raise "compiled app references checkout" if emitted.include?(RatcnPackageChecks::ROOT)
      native = RatcnPackageChecks.build_native(root, app, environment, "app.rb")
      verify_screen_layout(native)
      RatcnPackageChecks.retain_binary(native, ENV["R2R_RATCN_ROSTER_BINARY"])
      verify_report(native, root)
      verify_pty(native)
      verify_search(native)
      verify_persistence(native, root)
      verify_crud(native, root)
      verify_upgraded(native, root)
      verify_overtime(native, root)
      verify_conditions(native, root)
      verify_conditions_create(native, root)
      verify_duplicate_id(root, app, environment)
      verify_extra_field(root, app, environment)
      verify_read_only(root, app, environment)
      verify_native_conditions(root, app, environment)
    end
  end

  def self.verify_generated_files(app, root, env)
    examples = File.join(RatcnPackageChecks::ROOT, "examples")
    canonical = File.join(examples, "gpui_roster")
    changed = CrewRosterSync.sync(canonical: canonical, portable: app, check: true)
    raise "regenerate crew roster files: #{changed.join(', ')}" unless changed.empty?

    detached = File.join(root, "detached")
    FileUtils.mkdir_p(detached)
    File.symlink(File.join(RatcnPackageChecks::ROOT, "lib"), File.join(root, "lib"))
    %w[crew_roster gpui_roster].each { |name| FileUtils.cp_r(File.join(examples, name), detached) }
    copy = File.join(detached, "ratcn_roster")
    FileUtils.cp_r(app, copy)
    sync = File.join(detached, "gpui_roster/sync_ratcn.rb")
    command = [RbConfig.ruby, sync]
    RatcnPackageChecks.run(env, detached, *command, "--check")
    model = File.join(copy, "crew_member.rb")
    gpui = File.join(detached, "gpui_roster/app.rb")
    schema = File.join(copy, "schema.rb")
    File.binwrite(model, "model drift")
    File.binwrite(gpui, "app drift")
    File.unlink(schema)
    File.symlink(File.join(canonical, "schema.rb"), schema)
    _, error, status = Open3.capture3(env, *command, "--check", chdir: detached)
    unless !status.success? && error.include?(model) && error.include?(gpui) && error.include?(schema) &&
        File.binread(model) == "model drift" && File.binread(gpui) == "app drift" && File.symlink?(schema)
      raise "detached --check must report drift without writing"
    end
    RatcnPackageChecks.run(env, detached, *command)
    RatcnPackageChecks.run(env, detached, *command, "--check")
    raise "regeneration left a nonportable symlink" if File.symlink?(schema)
  end

  def self.verify_duplicate_id(root, app, environment)
    source = <<~'RUBY'
      require 'rustyruby/ratcn'
      Member = Data.define(:id, :name)
      members = [Member.new('1', 'Ada'), Member.new('1', 'Grace')]
      active = ''
      ratcn_panel do
        table :name, id: :crew, records: members, selected: active do |id|
          active = id
        end
        mount [button('sample', 'Sample')]
      end.run!
    RUBY
    File.write(File.join(app, "duplicate.rb"), source)
    native = RatcnPackageChecks.build_native(root, app, environment, "duplicate.rb")
    RatatuiTutorialChecks.with_session(native) do |session|
      message = session.finish
      unless !session.status.success? && message.include?('invalid or duplicate row ID in table "crew": "1"') &&
          session.output.include?("\e[?1006l")
        raise "duplicate row ID did not report an error after cleanup: #{message}"
      end
    end
  end

  def self.row_order(screen)
    screen.lines.filter_map { |line| line[/\b(Ada|Grace|Matz)\b.*\b(Engineer|Captain|Designer)\b/, 1] }
  end

  class Terminal < RatatuiTutorialChecks::Session
    def screen
      super.gsub(/[║█](?=\n|\z)/, "")
    end
  end

  def self.terminal(native, *args, **options)
    app = Terminal.new(native, *args, **options)
    yield app
  ensure
    app&.close
  end

  def self.sql(path, statement)
    code = "import sqlite3, sys, json; c = sqlite3.connect(sys.argv[1]); " \
      "rows = c.execute(sys.argv[2]).fetchall(); c.commit(); print(json.dumps(rows))"
    output, error, status = Open3.capture3("python3", "-c", code, path, statement)
    raise "fixture SQL failed: #{error}" unless status.success?
    require "json"
    JSON.parse(output)
  end

  def self.rows(path)
    sql(path, "SELECT id, name, role, department, hours FROM crew_members ORDER BY id")
  end

  def self.confirm_rejection(native, message, *args)
    output, error, status = Open3.capture3(native, *args)
    if status.success? || !error.include?(message) || output.include?("\e[?1049h")
      raise "expected a pre-TUI rejection for #{args.inspect}: #{output}#{error}"
    end
  end

  def self.seed(native, path)
    output, error, status = Open3.capture3(native, "--database", path, "--init-db")
    unless status.success? && output.include?("Database seeded:") && !output.include?("\e[?1049h")
      raise "explicit initialization failed: #{output}#{error}"
    end
  end

  def self.verify_crud(native, root)
    path = File.join(root, "disposable CRUD.sqlite")
    seed(native, path)
    sql(path, "DELETE FROM crew_members")
    terminal(native, "--database", path, columns: 110) do |app|
      app.await("empty roster offers New member") { |screen, _| screen.include?("New member") && !screen.include?("Ada") }
      app.key("\t\tNora")
      app.await("unselected form can hold a draft") { |screen, _| screen.lines.any? { |line| line.strip == "Nora" } }
      RatcnPackageChecks.click(app, "New member")
      app.await("New preserves existing initial input") do |screen, _|
        screen.include?("Creating crew member") && screen.lines.any? { |line| line.strip == "Nora" }
      end
      RatcnPackageChecks.click(app, "Save")
      app.await("incomplete create is rejected without losing draft") do |screen, _|
        screen.include?("Role is required") && screen.lines.any? { |line| line.strip == "Nora" }
      end
      app.key("\e[Z" * 3 + "Analyst\tOperations\t45\t\r")
      app.await("empty roster creates Nora with computed overtime") do |screen, _|
        screen.include?("Created 4: Nora") && screen.match?(/Nora.*Analyst.*Operations.*45/) &&
          overtime_details?(screen, 5, true)
      end
      raise "wrong created row" unless rows(path) == [[4, "Nora", "Analyst", "Operations", 45]]

      RatcnPackageChecks.click(app, "Delete member")
      app.await("confirmation names the saved deletion target") { |screen, _| screen.include?("Delete Nora (ID 4)?") }
      app.key("\r")
      app.await("default Cancel preserves Nora") { |screen, _| screen.include?("Deletion cancelled") && screen.include?("Nora") }
      raise "cancel deleted Nora" unless rows(path).length == 1

      sql(path, "UPDATE crew_members SET role = 'Lead' WHERE id = 4")
      app.key("\r")
      app.await("exact focus restored on the Delete button") { |screen, _| screen.include?("Delete Nora (ID 4)?") }
      app.key("\t\r")
      app.await("stale delete retains the accepted row") do |screen, _|
        screen.include?("Crew member changed or was removed.") && screen.match?(/Nora.*Analyst/)
      end
      raise "stale delete changed SQLite" unless rows(path) == [[4, "Nora", "Lead", "Operations", 45]]
      RatcnPackageChecks.finish_mouse_pty(app)
    end

    terminal(native, "--database", path, columns: 110) do |app|
      app.await("reopen sees the external change") { |screen, _| screen.match?(/Nora.*Lead.*Operations.*45/) }
      app.key("\e[B\r")
      app.await("accept current saved row") { |screen, _| screen.include?("Editing 4: Nora") }
      RatcnPackageChecks.click(app, "Delete member")
      app.await("reopened record still has stable ID") { |screen, _| screen.include?("Delete Nora (ID 4)?") }
      app.key("\t\r")
      app.await("confirmed delete removes Nora") { |screen, _| screen.include?("Deleted 4: Nora") && !screen.match?(/Nora.*Lead/) }
      RatcnPackageChecks.finish_mouse_pty(app)
    end
    raise "confirmed delete did not remove the row" unless rows(path).empty?

    terminal(native, columns: 110) do |app|
      app.await("session roster starts at Ada") { |screen, _| screen.include?("Ada") }
      RatcnPackageChecks.click(app, "New member")
      app.await("session draft") { |screen, _| screen.include?("Creating crew member") }
      app.key("\e[Z" * 6 + "Nora\tAnalyst\tOperations\t45\t\r")
      app.await("session-only create assigns ID 4") { |screen, _| screen.include?("Created 4: Nora") }
      RatcnPackageChecks.click(app, "Delete member")
      app.await("session-only deletion target") { |screen, _| screen.include?("Delete Nora (ID 4)?") }
      app.key("\t\r")
      app.await("session-only delete") { |screen, _| screen.include?("Deleted 4: Nora") }
      RatcnPackageChecks.click(app, "New member")
      app.await("second session draft") { |screen, _| screen.include?("Creating crew member") }
      app.key("\e[Z" * 6 + "Tia\tAnalyst\tOperations\t2\t\r")
      app.await("session IDs are not reused") { |screen, _| screen.include?("Created 5: Tia") }
      RatcnPackageChecks.finish_mouse_pty(app)
    end
    puts "Installed Ratcn passed empty creation, confirmation/cancel, stale delete, persistent and memory CRUD."
  end

  def self.verify_persistence(native, root)
    path = File.join(root, "shared roster.sqlite")
    confirm_rejection(native, "Could not open existing database", "--database", path)
    raise "open created a missing database" if File.exist?(path)
    confirm_rejection(native, "--init-db requires --database PATH", "--init-db")
    seed(native, path)
    raise "wrong seed" unless rows(path) == [[1, "Ada", "Engineer", "Engineering", 12], [2, "Grace", "Captain", "Operations", 2], [3, "Matz", "Designer", "Design", 7]]
    original = File.binread(path)
    confirm_rejection(native, "Could not initialize new database", "--database", path, "--init-db")
    raise "initialize changed an existing populated database" unless File.binread(path) == original

    empty = File.join(root, "empty.sqlite")
    seed(native, empty)
    sql(empty, "DELETE FROM crew_members")
    original = File.binread(empty)
    confirm_rejection(native, "Could not initialize new database", "--database", empty, "--init-db")
    terminal(native, "--database", empty) do |app|
      app.await("existing empty database stays empty") { |screen, _| screen.include?("Choose a crew member") && row_order(screen).empty? }
      RatcnPackageChecks.finish_mouse_pty(app)
    end
    raise "opening reseeded an existing empty table" unless rows(empty).empty? && File.binread(empty) == original

    blank = File.join(root, "zero-byte.sqlite")
    File.write(blank, "")
    confirm_rejection(native, "Incompatible roster database", "--database", blank)
    confirm_rejection(native, "Could not initialize new database", "--database", blank, "--init-db")
    raise "existing zero-byte file was modified" unless File.size(blank).zero?

    unrelated = File.join(root, "unrelated.sqlite")
    sql(unrelated, "CREATE TABLE crew_members (id TEXT PRIMARY KEY)")
    original = File.binread(unrelated)
    confirm_rejection(native, "Incompatible roster database", "--database", unrelated)
    confirm_rejection(native, "Could not initialize new database", "--database", unrelated, "--init-db")
    raise "unrelated database was modified" unless File.binread(unrelated) == original

    verify_pty(native, "--database", path)
    raise "successful PTY save did not reach SQLite" unless rows(path)[1] == [2, "Grace", "Captain", "Operations", 15]
    verify_rejected_save(native, path, 15, 8, "Crew member changed or was removed.") do
      sql(path, "UPDATE crew_members SET department = 'External' WHERE id = 2")
    end
    raise "stale draft overwrote an external change" unless rows(path)[1] == [2, "Grace", "Captain", "External", 15]
    sql(path, "CREATE TRIGGER deny_hours BEFORE UPDATE ON crew_members WHEN NEW.hours = 99 BEGIN SELECT RAISE(ABORT, 'test rejected hours'); END")
    verify_rejected_save(native, path, 15, 99, "Could not save crew member: test rejected hours") {}
    raise "rejected draft was written" unless rows(path)[1] == [2, "Grace", "Captain", "External", 15]
    puts "Installed Ratcn persisted to the shared SQLite schema and protected missing, incompatible, empty and concurrent data."
  end

  def self.verify_rejected_save(native, path, baseline, draft, error)
    terminal(native, "--database", path) do |app|
      app.await("reopen sees saved hours #{baseline}") { |screen, _| screen.lines.any? { |line| line.match?(/Grace.*Captain.*#{baseline}\b/) } }
      app.key("\e[B\e[B\r")
      app.await("select persisted Grace") { |screen, _| screen.include?("Editing 2: Grace") }
      app.key("\t" * 5 + "\e[H" + "\e[3~" * baseline.to_s.length + draft.to_s)
      app.await("enter local hours draft") { |screen, _| screen.lines.any? { |line| line.strip == draft.to_s } }
      yield
      app.key("\t\r")
      app.await("failed SQLite save retains draft") do |screen, _|
        screen.include?(error) && screen.lines.any? { |line| line.strip == draft.to_s }
      end
      app.key("\t\r")
      app.await("failed SQLite save retains baseline") do |screen, _|
        screen.include?("Draft reverted") && screen.lines.any? { |line| line.strip == baseline.to_s }
      end
      RatcnPackageChecks.finish_mouse_pty(app)
    end
  end

  def self.verify_conditions(native, root)
    path = File.join(root, "conditions.sqlite")
    seed(native, path)
    terminal(native, "--database", path, rows: 24, columns: 80) do |app|
      app.await("roster opens") { |screen, _| row_order(screen) == %w[Ada Grace Matz] }
      app.key("\e[B\e[B\r" + "\t" * 4)
      replace_field(app, "Operations", "Unassigned")
      app.key("\t")
      replace_field(app, "2", "40")
      app.key("\t\r")
      app.await("40 unassigned hours accepted") { |screen, _| screen.include?("Saved 2: Grace") }
      raise "40-hour update did not persist" unless rows(path)[1].last(2) == ["Unassigned", 40]
      raise "40 hours shows an overtime warning" if app.screen.include?("Warning: Overtime shift")

      app.key("\e[Z\e[Z")
      replace_field(app, "Unassigned", "  uNaSsIgNeD  ")
      app.key("\t")
      replace_field(app, "40", "41")
      app.key("\t\r")
      app.await("41 unassigned hours rejected", seconds: 3) do |screen, _|
        screen.include?("Choose a department for overtime.") && screen.include?("uNaSsIgNeD") &&
          screen.lines.any? { |line| line.strip == "41" } && !screen.include?("Warning: Overtime shift")
      end
      raise "invalid draft changed SQLite" unless rows(path)[1].last(2) == ["Unassigned", 40]

      app.key("\e[Z\e[Z")
      replace_field(app, "  uNaSsIgNeD  ", "Operations")
      app.key("\t\t\r")
      app.await("corrected 41-hour save displays the selected saved warning") do |screen, _|
        screen.include?("Saved 2: Grace") && screen.include?("Warning: Overtime shift")
      end
      raise "corrected update did not persist" unless rows(path)[1].last(2) == ["Operations", 41]
      app.key("\e[Z")
      replace_field(app, "41", "40")
      app.key("\t\r")
      app.await("warning clears after a saved drop to 40") do |screen, _|
        screen.include?("Saved 2: Grace") && !screen.include?("Warning: Overtime shift") &&
          screen.lines.any? { |line| line.match?(/Grace.*Operations.*40/) }
      end
      RatcnPackageChecks.finish_mouse_pty(app)
    end
    puts "Installed Ratcn passed overtime condition boundaries, retained drafts and visible saved highlight."
  end

  def self.verify_conditions_create(native, root)
    path = File.join(root, "create conditions.sqlite")
    seed(native, path)
    terminal(native, "--database", path, rows: 24, columns: 80) do |app|
      app.await("create roster opens") { |screen, _| screen.include?("New member") }
      RatcnPackageChecks.click(app, "New member")
      app.await("new draft") { |screen, _| screen.include?("Creating crew member") }
      app.key("\e[Z" * 6 + "Nora\tAnalyst\t  uNaSsIgNeD  \t41\t\r")
      app.await("invalid new member rejected") do |screen, _|
        screen.include?("Choose a department for overtime.") && screen.include?("Nora") && screen.include?("uNaSsIgNeD")
      end
      raise "invalid creation changed SQLite" unless rows(path).size == 3
      app.key("\e[Z")
      replace_field(app, "41", "40")
      app.key("\t\r")
      app.await("corrected new member is accepted") { |screen, _| screen.include?("Created 4: Nora") }
      unless rows(path).last == [4, "Nora", "Analyst", "uNaSsIgNeD", 40]
        raise "corrected creation did not persist"
      end
      RatcnPackageChecks.finish_mouse_pty(app)
    end
  end

  def self.verify_native_conditions(root, app, environment)
    source = File.read(File.join(app, "app.rb"))
    CrewRoster::RESOURCE.validations.each do |rule|
      guard = /^      elsif #{Regexp.escape(rule.name.to_s)}\(.*\n        status = .*\n/
      raise "generated validation guard missing" unless source.sub!(guard, "")
    end
    File.write(File.join(app, "native_rules_probe.rb"), source)
    probe = File.join(root, "rules-probe")
    FileUtils.mkdir_p(probe)
    native = RatcnPackageChecks.build_native(probe, app, environment, "native_rules_probe.rb")
    verify_conditions(native, probe)
    verify_conditions_create(native, probe)
    puts "Native store rejects create and update even with the Ruby guard removed."
  end

  def self.replace_field(app, before, after)
    app.key("\e[H" + "\e[3~" * before.length + after)
  end

  def self.overtime_details?(screen, extra, overtime)
    screen.lines.any? { |line| line.match?(/Saved details +Overtime hours: #{extra} +Overtime: #{overtime}\b/) }
  end

  def self.verify_overtime(native, root)
    path = File.join(root, "disposable overtime.sqlite")
    seed(native, path)
    terminal(native, "--database", path, columns: 110) do |app|
      app.await("crew table opens") { |screen, _| row_order(screen) == %w[Ada Grace Matz] }
      app.key("\e[B\e[B\r")
      app.await("selection shows both saved overtime fields") { |screen, _| overtime_details?(screen, 0, false) }
      app.key("\t" * 5)
      current = "2"
      [[39, 0, false], [40, 0, false], [45, 5, true]].each do |hours, extra, overtime|
        app.key("\e[H" + "\e[3~" * current.length + hours.to_s + "\t\r")
        app.await("saved overtime at #{hours} hours") do |screen, _|
          screen.include?("Saved 2: Grace") && overtime_details?(screen, extra, overtime) &&
            screen.lines.any? { |line| line.match?(/Grace +Captain +Operations +#{hours}\s*$/) }
        end
        current = hours.to_s
        app.key("\e[Z")
      end
      RatcnPackageChecks.finish_mouse_pty(app)
    end
    terminal(native, "--database", path, columns: 110) do |app|
      app.await("reopened crew table") { |screen, _| row_order(screen) == %w[Ada Grace Matz] }
      app.key("\e[B\e[B\r")
      app.await("reopen recomputes Grace overtime") { |screen, _| overtime_details?(screen, 5, true) }
      RatcnPackageChecks.finish_mouse_pty(app)
    end
    columns = sql(path, "PRAGMA table_info('crew_members')").map { |row| row[1] }
    raise "stored schema includes computed columns" unless columns == %w[id name role department hours]
    raise "saved hours missing" unless sql(path, "SELECT hours FROM crew_members WHERE id = 2") == [[45]]
    puts "Installed Ratcn derives overtime at 39, 40 and 45 hours and recomputes it on reopen."
  end

  def self.verify_screen_layout(native)
    terminal(native, rows: 24, columns: 80) do |app|
      app.await("declared roster layout", seconds: 3) do |screen, _|
        headings = screen.lines.map(&:strip)
        headings.include?("Crew Roster  |  Shift report below (Tab)") && headings.include?("Search crew") &&
          headings.include?("-- Identity --") && headings.include?("-- Assignment --") &&
          headings.any? { |line| line.match?(/\AName +Role +Department +Hours\z/) }
      end
      app.key("\e[B\e[B\r")
      app.await("saved overtime details are separate from the table") do |screen, _|
        screen.include?("Editing 2: Grace") && overtime_details?(screen, 0, false) &&
          screen.lines.any? { |line| line.match?(/Grace +Captain +Operations +2\s*$/) }
      end
      before = app.output.bytesize
      app.resize(13, 80)
      app.await("short viewport redraw") { |_, raw| raw.byteslice(before..).include?("\e[?25l") }
      app.key("\t" * 5)
      app.await("small viewport follows focus to Hours") do |screen, _|
        screen.lines.any? { |line| line.match?(/\AHours\s/) } &&
          screen.lines.any? { |line| line.match?(/\A2\s/) }
      end
      replace_field(app, "2", "45")
      app.key("\t\r\e[6~")
      app.await("scroll reaches refreshed details and warning") do |screen, _|
        screen.include?("Saved 2: Grace") && overtime_details?(screen, 5, true) && screen.include?("Warning: Overtime shift") &&
          report_line?(screen, "Total", 3, 64, 5)
      end
      RatcnPackageChecks.finish_mouse_pty(app)
    end
    puts "Installed Ratcn displays declared headings, saved details, and the report after viewport scrolling."
  end

  def self.report_line?(screen, label, members, hours, overtime_hours)
    screen.lines.any? do |line|
      line.strip == "#{label} · Members #{members} · Hours #{hours} · Overtime hours #{overtime_hours}"
    end
  end

  def self.verify_report(native, root)
    path = File.join(root, "report.sqlite")
    seed(native, path)
    sql(path, "UPDATE crew_members SET hours = 41 WHERE id = 3")
    terminal(native, "--database", path, rows: 36, columns: 110) do |app|
      app.await("shared report opens with all crew") do |screen, _|
        screen.include?("Shift report") && row_order(screen) == %w[Ada Grace Matz] && report_line?(screen, "Total", 3, 55, 1)
      end
      RatcnPackageChecks.click(app, "Group by Department")
      app.await("grouping keeps overall total and lists departments in order") do |screen, _|
        groups = screen.lines.filter_map { |line| line[/\A(Design|Engineering|Operations) · Members/, 1] }
        groups == %w[Design Engineering Operations] && report_line?(screen, "Total", 3, 55, 1) &&
          report_line?(screen, "Engineering", 1, 12, 0) && report_line?(screen, "Operations", 1, 2, 0) &&
          report_line?(screen, "Design", 1, 41, 1)
      end
      RatcnPackageChecks.click(app, "Regular")
      app.await("regular mode filters table and report") do |screen, _|
        screen.include?("■ Regular") && row_order(screen) == %w[Ada Grace] && report_line?(screen, "Total", 2, 14, 0)
      end
      RatcnPackageChecks.click(app, "□ Overtime")
      app.await("overtime mode filters table and report") do |screen, _|
        screen.include?("■ Overtime") && !screen.include?("■ Regular") && row_order(screen) == %w[Matz] &&
          report_line?(screen, "Total", 1, 41, 1)
      end
      RatcnPackageChecks.click(app, "Type and press Enter")
      app.key("Operations\r")
      app.await("search intersects overtime and renders zero total") do |screen, _|
        screen.include?("■ Overtime") && row_order(screen).empty? && report_line?(screen, "Total", 0, 0, 0) &&
          !screen.lines.any? { |line| line.start_with?("Operations · Members") }
      end
      RatcnPackageChecks.click(app, "□ All")
      app.await("changing report mode preserves current search") do |screen, _|
        screen.include?("■ All") && row_order(screen) == %w[Grace] && report_line?(screen, "Total", 1, 2, 0)
      end
      app.key("\e[Z" * 10 + "\e[B\r")
      app.await("filtered row still edits Grace by ID") { |screen, _| screen.include?("Editing 2: Grace") }
      app.key("\t" * 5)
      replace_field(app, "2", "45")
      app.key("\t\r")
      app.await("saving refreshes subtotal and overall report") do |screen, _|
        screen.include?("Saved 2: Grace") && report_line?(screen, "Total", 1, 45, 5) && report_line?(screen, "Operations", 1, 45, 5)
      end
      RatcnPackageChecks.click(app, "Delete member")
      app.await("report deletion targets Grace") { |screen, _| screen.include?("Delete Grace (ID 2)?") }
      app.key("\t\r")
      app.await("deletion refreshes report") do |screen, _|
        screen.include?("Deleted 2: Grace") && report_line?(screen, "Total", 0, 0, 0)
      end
      RatcnPackageChecks.click(app, "New member")
      app.await("new report member draft") { |screen, _| screen.include?("Creating crew member") }
      app.key("\e[Z" * 6 + "Nora\tAnalyst\tOperations\t47\t\r")
      app.await("creation refreshes report") do |screen, _|
        screen.include?("Created 4: Nora") && report_line?(screen, "Total", 1, 47, 7)
      end
      RatcnPackageChecks.finish_mouse_pty(app)
    end
    raise "report CRUD changed the wrong member" unless rows(path).map { |row| [row[1], row.last] } == [["Ada", 12], ["Matz", 41], ["Nora", 47]]

    overflow = File.join(root, "report overflow.sqlite")
    seed(native, overflow)
    sql(overflow, "UPDATE crew_members SET hours = 9223372036854775807 WHERE id IN (1, 3)")
    terminal(native, "--database", overflow, rows: 36, columns: 110) do |app|
      app.await("report aggregates beyond i64 range") do |screen, _|
        report_line?(screen, "Total", 3, 18_446_744_073_709_551_616, 18_446_744_073_709_551_534)
      end
      RatcnPackageChecks.finish_mouse_pty(app)
    end
    puts "Installed Ratcn verifies report filters, grouped totals, search, CRUD refresh and wide aggregation."
  end

  def self.verify_search(native)
    terminal(native) do |app|
      app.await("searchable roster") { |screen, _| row_order(screen) == %w[Ada Grace Matz] }
      app.key("\toperations\r")
      app.await("search uses department metadata") { |screen, _| row_order(screen) == %w[Grace] }
      app.key("\e[Z\e[B\r")
      app.await("filtered row still identifies Grace") { |screen, _| screen.include?("Editing 2: Grace") }
      RatcnPackageChecks.finish_mouse_pty(app)
    end
  end

  def self.verify_upgraded(native, root)
    path = File.join(root, "upgraded.sqlite")
    sql(path, "CREATE TABLE crew_members (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, role TEXT NOT NULL, hours INTEGER NOT NULL)")
    sql(path, "INSERT INTO crew_members (name, role, hours) VALUES ('Ada', 'Engineer', 12)")
    sql(path, "ALTER TABLE crew_members ADD COLUMN department TEXT NOT NULL DEFAULT 'Unassigned'")
    terminal(native, "--database", path) do |app|
      app.await("upgraded order loads the correct columns") { |screen, _| screen.lines.any? { |line| line.match?(/Ada.*Engineer.*Unassigned.*12/) } }
      app.key("\e[B\r" + "\t" * 4 + "\e[H" + "\e[3~" * "Unassigned".length + "Navigation\t\t\r")
      app.await("department saves on an upgraded database") { |screen, _| screen.include?("Saved 1: Ada") }
      RatcnPackageChecks.finish_mouse_pty(app)
    end
    raise "wrong upgraded database row" unless rows(path) == [[1, "Ada", "Engineer", "Navigation", 12]]
    unless sql(path, "PRAGMA table_info('crew_members')").map { |row| row[1] } == %w[id name role hours department]
      raise "opening the roster changed the upgraded schema"
    end
  end

  def self.verify_extra_field(root, app, environment)
    base = CrewRoster::RESOURCE
    labels = %w[Red Blue Amber]
    variant = CrewRoster::Resource.new(base.model, table: base.table) do
      base.fields.each do |item|
        field(item.name, item.type, required: item.required, searchable: item.searchable,
          sortable: item.sortable, min: item.min, label: item.label)
      end
      field(:radio, :string)
      screen :schedule, title: "Watch Schedule" do
        search :radio, label: "Find watch"
        table :hours, :name, :role, :department, :radio
        section "Watch assignment", :hours, :department
        section "Crew identity", :name, :role
        section "Communications", :radio
      end
      base.rows.each_with_index do |row, index|
        seed(**row.reject { |key, _| key == :id }, radio: labels.fetch(index))
      end
    end
    variant_dir = File.join(root, "variant")
    FileUtils.cp_r(app, variant_dir)
    generated = CrewRosterRatcn.render(variant)
    if generated.fetch("app.rb").match?(/New member|Delete member|database\.create|database\.delete/)
      raise "the default read/update resource must omit create and delete"
    end
    if generated.fetch("crew_member.rb").include?("overtime") || generated.fetch("app.rb").include?("def overtime")
      raise "a resource without computed fields must generate no overtime helpers or columns"
    end
    generated.each { |name, data| File.binwrite(File.join(variant_dir, name), data) }
    variant_build = File.join(root, "variant-build")
    FileUtils.mkdir_p(variant_build)
    native = RatcnPackageChecks.build_native(variant_build, variant_dir, environment, "app.rb")
    path = File.join(root, "variant.sqlite")
    seed(native, path)
    terminal(native, "--database", path) do |session|
      session.await("reordered screen declaration") do |screen, _|
        lines = screen.lines.map(&:strip)
        lines.include?("Watch Schedule") && lines.include?("Find watch") &&
          lines.any? { |line| line.match?(/\AHours +Name +Role +Department +Radio\z/) } &&
          lines.grep(/\A-- .+ --\z/) == ["-- Watch assignment --", "-- Crew identity --", "-- Communications --"] &&
          lines.grep(/\A(Hours|Department|Name|Role|Radio)\z/).uniq == %w[Hours Department Name Role Radio]
      end
      session.key("\tcaptain\r")
      session.await("search ignores role, which is outside the screen search fields") do |screen, _|
        screen.include?("captain") && row_order(screen).empty?
      end
      replace_field(session, "captain", "Blue")
      session.key("\r")
      session.await("search uses the declared Radio field") { |screen, _| row_order(screen) == %w[Grace] }
      replace_field(session, "Blue", "")
      session.key("\r\e[Z\e5")
      session.await("generated Radio column sorts") { |screen, _| row_order(screen) == %w[Matz Grace Ada] }
      session.key("\e[B\e[B\r" + "\t" * 6 + "\e[H" + "\e[3~" * 4 + "\t\r")
      session.await("generated Radio field is required") { |screen, _| screen.include?("Radio is required") }
      session.key("\e[ZZulu\t\r")
      session.await("saving the Radio sort key moves Grace") do |screen, _|
        screen.include?("Saved 2: Grace") && row_order(screen) == %w[Matz Ada Grace]
      end
      RatcnPackageChecks.finish_mouse_pty(session)
    end
    terminal(native, "--database", path) do |session|
      session.await("reopening loads generated Radio field") { |screen, _| screen.lines.any? { |line| line.match?(/Grace.*Zulu/) } }
      session.key("\e[B\e[B\r" + "\t" * 6 + "\e[H" + "\e[3~" * 4 + "Local")
      session.await("local Radio draft held") { |screen, _| screen.lines.any? { |line| line.strip == "Local" } }
      sql(path, "UPDATE crew_members SET radio = 'Remote' WHERE id = 2")
      session.key("\t\r")
      session.await("CAS protects generated Radio field") do |screen, _|
        screen.include?("Crew member changed or was removed.") && screen.lines.any? { |line| line.strip == "Local" }
      end
      RatcnPackageChecks.finish_mouse_pty(session)
    end
    unless sql(path, "SELECT name, role, department, hours, radio FROM crew_members WHERE id = 2") == [["Grace", "Captain", "Operations", 2, "Remote"]]
      raise "reordered form did not preserve schema parameter order or CAS"
    end
    puts "Installed Ratcn honors a reordered screen variant and preserves field persistence."
  end

  def self.verify_read_only(root, app, environment)
    base = CrewRoster::RESOURCE
    resource = CrewRoster::Resource.new(base.model, table: base.table) do
      actions :read
      base.fields.each do |item|
        field(item.name, item.type, required: item.required, searchable: item.searchable,
          sortable: item.sortable, min: item.min, label: item.label)
      end
      base.rows.each { |row| seed(**row.reject { |key, _| key == :id }) }
    end
    variant = File.join(root, "read-only")
    FileUtils.cp_r(app, variant)
    CrewRosterRatcn.render(resource).each { |name, data| File.binwrite(File.join(variant, name), data) }
    build = File.join(root, "read-only-build")
    FileUtils.mkdir_p(build)
    native = RatcnPackageChecks.build_native(build, variant, environment, "app.rb")
    terminal(native) do |session|
      screen = session.await("read-only resource shows the roster") { |s, _| row_order(s) == %w[Ada Grace Matz] }
      raise "read-only resource exposes a mutating control" if screen.match?(/Save|Revert|New member|Delete member/)
      session.key("\e[B\r")
      session.await("read-only resource can select a member") { |s, _| s.include?("Editing 1: Ada") }
      RatcnPackageChecks.finish_mouse_pty(session)
    end
  end

  def self.verify_pty(native, *args)
    terminal(native, *args) do |app|
      app.await("roster initially shows all crew") { |screen, _| row_order(screen) == %w[Ada Grace Matz] }
      app.key("\e[B\e[B\r")
      app.await("Enter populates Grace's editor by ID") do |screen, _|
        screen.include?("Editing 2: Grace") && screen.lines.any? { |line| line.strip == "Captain" }
      end
      app.key("\e4")
      app.await("hours sort is numeric and preserves Grace") do |screen, _|
        row_order(screen) == %w[Grace Matz Ada] && screen.include?("Editing 2: Grace")
      end
      app.key("\r" + "\t" * 4 + "\e[H" + "\e[3~" * "Operations".length + "\t\t\r")
      app.await("blank required department blocks save") { |screen, _| screen.include?("Department is required") }
      app.key("\e[Z\e[ZOperations\t\e[H\e[3~oops\t\r")
      app.await("non-numeric hours preserves the draft") do |screen, _|
        screen.include?("Hours must be a nonnegative whole number") &&
          screen.lines.any? { |line| line.strip == "oops" } && row_order(screen) == %w[Grace Matz Ada]
      end

      app.key("\e[Z" * 6 + "\e[B\r")
      app.await("dirty draft blocks switching to Matz") do |screen, _|
        screen.include?("Save or revert before switching") &&
          screen.lines.any? { |line| line.strip == "Grace" } && screen.lines.any? { |line| line.strip == "oops" }
      end
      app.key("\t" * 7 + "\r")
      app.await("Revert restores Grace's hours") { |screen, _| screen.include?("Draft reverted") && screen.lines.any? { |line| line.strip == "2" } }

      app.key("\e[Z\e[Z\e[H\e[3~15\t\r")
      app.await("saving the active sort field reorders the same ID") do |screen, _|
        screen.include?("Saved 2: Grace") && row_order(screen) == %w[Matz Ada Grace] &&
          screen.lines.any? { |line| line.match?(/Grace.*Captain.*15/) }
      end
      app.key("\e[Z" * 6 + "s")
      app.await("keyboard sort shortcut reverses the active column") { |screen, _| row_order(screen) == %w[Grace Ada Matz] }
      app.key("\e[A\r")
      app.await("clean draft permits editing a different stable ID") { |screen, _| screen.include?("Editing 1: Ada") }
      RatcnPackageChecks.finish_mouse_pty(app)
    end
    puts "Installed Ratcn roster passed numeric sort, stable editing, validation, draft protection, save/revert and cleanup."
  end
end

RatcnRosterChecks.verify if $PROGRAM_NAME == __FILE__
