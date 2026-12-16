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
      verify_generated_files(app, root)
      RatcnPackageChecks.run(environment, app, RbConfig.ruby, File.join(bin, "bundle"), "check")
      emitted = RatcnPackageChecks.run(environment, app, RbConfig.ruby, File.join(bin, "bundle"), "exec",
        RbConfig.ruby, File.join(bin, "rustyrb"), "emit", "app.rb")
      raise "compiled app references checkout" if emitted.include?(RatcnPackageChecks::ROOT)
      native = RatcnPackageChecks.build_native(root, app, environment, "app.rb")
      verify_pty(native)
      verify_persistence(native, root)
      RatcnPackageChecks.retain_binary(native, ENV["R2R_RATCN_ROSTER_BINARY"])
      verify_duplicate_id(root, app, environment)
    end
  end

  def self.verify_generated_files(app, root)
    canonical = File.join(RatcnPackageChecks::ROOT, "examples/gpui_roster")
    changed = CrewRosterSync.sync(canonical: canonical, portable: app, check: true)
    raise "regenerate Ratcn roster files: #{changed.join(', ')}" unless changed.empty?

    scratch = File.join(root, "generated-file-check")
    FileUtils.mkdir_p(scratch)
    files = %w[schema.rb sample_crew.csv crew_member.rb]
    drift = "drift\n"
    schema_copy = File.join(scratch, "schema.rb")
    File.symlink(File.join(canonical, "schema.rb"), schema_copy)
    files.drop(1).each { |file| File.binwrite(File.join(scratch, file), drift) }
    changed = CrewRosterSync.sync(canonical: canonical, portable: scratch, check: true)
    unless changed == files && File.symlink?(schema_copy) &&
        files.drop(1).all? { |file| File.binread(File.join(scratch, file)) == drift }
      raise "roster --check must report drift without writing"
    end

    updated = CrewRosterSync.sync(canonical: canonical, portable: scratch)
    unless updated == files && !File.symlink?(schema_copy) && files.all? { |file| FileUtils.compare_file(File.join(scratch, file), File.join(app, file)) } &&
        CrewRosterSync.sync(canonical: canonical, portable: scratch).empty?
      raise "roster regeneration must restore all three portable files deterministically"
    end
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

  def self.terminal(native, *args)
    app = RatatuiTutorialChecks::Session.new(native, *args)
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
    sql(path, "SELECT id, name, role, hours FROM crew_members ORDER BY id")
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

  def self.verify_persistence(native, root)
    path = File.join(root, "shared roster.sqlite")
    confirm_rejection(native, "Could not open existing database", "--database", path)
    raise "open created a missing database" if File.exist?(path)
    confirm_rejection(native, "--init-db requires --database PATH", "--init-db")
    seed(native, path)
    raise "wrong seed" unless rows(path) == [[1, "Ada", "Engineer", 12], [2, "Grace", "Captain", 2], [3, "Matz", "Designer", 7]]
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
    raise "successful PTY save did not reach SQLite" unless rows(path)[1] == [2, "Grace", "Captain", 15]
    verify_rejected_save(native, path, 15, 8, "Crew member changed or was removed.") do
      sql(path, "UPDATE crew_members SET hours = 44 WHERE id = 2")
    end
    raise "stale draft overwrote an external change" unless rows(path)[1][3] == 44
    sql(path, "CREATE TRIGGER deny_hours BEFORE UPDATE ON crew_members WHEN NEW.hours = 99 BEGIN SELECT RAISE(ABORT, 'test rejected hours'); END")
    verify_rejected_save(native, path, 44, 99, "Could not save crew member: test rejected hours") {}
    raise "rejected draft was written" unless rows(path)[1][3] == 44
    puts "Installed Ratcn persisted to the shared SQLite schema and protected missing, incompatible, empty and concurrent data."
  end

  def self.verify_rejected_save(native, path, baseline, draft, error)
    terminal(native, "--database", path) do |app|
      app.await("reopen sees saved hours #{baseline}") { |screen, _| screen.lines.any? { |line| line.match?(/Grace.*Captain.*#{baseline}\b/) } }
      app.key("\e[B\e[B\r")
      app.await("select persisted Grace") { |screen, _| screen.include?("Editing 2: Grace") }
      app.key("\t\t\t\e[H" + "\e[3~" * baseline.to_s.length + draft.to_s)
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

  def self.verify_pty(native, *args)
    terminal(native, *args) do |app|
      app.await("roster initially shows all crew") { |screen, _| row_order(screen) == %w[Ada Grace Matz] }
      app.key("\e[B\e[B\r")
      app.await("Enter populates Grace's editor by ID") do |screen, _|
        screen.include?("Editing 2: Grace") && screen.lines.any? { |line| line.strip == "Captain" }
      end
      app.key("\e3")
      app.await("hours sort is numeric and preserves Grace") do |screen, _|
        row_order(screen) == %w[Grace Matz Ada] && screen.include?("Editing 2: Grace")
      end
      app.key("\r\t\t\t\e[H\e[3~oops\t\r")
      app.await("non-numeric hours preserves the draft") do |screen, _|
        screen.include?("Hours must be a nonnegative whole number") &&
          screen.lines.any? { |line| line.strip == "oops" } && row_order(screen) == %w[Grace Matz Ada]
      end

      app.key("\e[Z" * 4 + "\e[B\r")
      app.await("dirty draft blocks switching to Matz") do |screen, _|
        screen.include?("Save or revert before switching") &&
          screen.lines.any? { |line| line.strip == "Grace" } && screen.lines.any? { |line| line.strip == "oops" }
      end
      app.key("\t" * 5 + "\r")
      app.await("Revert restores Grace's hours") { |screen, _| screen.include?("Draft reverted") && screen.lines.any? { |line| line.strip == "2" } }

      app.key("\e[Z\e[Z\e[H\e[3~15\t\r")
      app.await("saving the active sort field reorders the same ID") do |screen, _|
        screen.include?("Saved 2: Grace") && row_order(screen) == %w[Matz Ada Grace] &&
          screen.lines.any? { |line| line.match?(/Grace.*Captain.*15/) }
      end
      app.key("\e[Z" * 4 + "s")
      app.await("keyboard sort shortcut reverses the active column") { |screen, _| row_order(screen) == %w[Grace Ada Matz] }
      app.key("\e[A\r")
      app.await("clean draft permits editing a different stable ID") { |screen, _| screen.include?("Editing 1: Ada") }
      RatcnPackageChecks.finish_mouse_pty(app)
    end
    puts "Installed Ratcn roster passed numeric sort, stable editing, validation, draft protection, save/revert and cleanup."
  end
end

RatcnRosterChecks.verify if $PROGRAM_NAME == __FILE__
