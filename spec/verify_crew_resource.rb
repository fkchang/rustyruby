require "open3"
require "fileutils"
require "rbconfig"
require "tmpdir"
require_relative "../examples/crew_roster/resource"

module CrewResourceChecks
  ROOT = File.expand_path("../examples/crew_roster", __dir__)

  def self.sqlite(path, sql)
    output, error, status = Open3.capture3("sqlite3", "-batch", "-bail", path, sql)
    raise error unless status.success?
    output
  end

  def self.upgrade(path, success:)
    output, error, status = Open3.capture3(RbConfig.ruby, File.join(ROOT, "upgrade.rb"), path)
    raise "#{output}#{error}" unless status.success? == success
  end

  def self.verify_actions(resource)
    raise "missing actions" unless resource.actions == %i[create read update delete]
    raise "missing confirmation" unless resource.confirm?(:delete) && !resource.confirm?(:update)
    limited = CrewRoster::Resource.new("Member", table: "members") do
      actions :read, :update
      field :name, :string
    end
    begin
      limited.sql_for(:delete)
      raise "generated a disabled delete"
    rescue ArgumentError => error
      raise unless error.message.include?("undeclared")
    end

    # Use SQLite's parameter binding to test the same placeholders as the apps.
    run = lambda do |action, *values|
      binds = values.each_with_index.map { |value, index| ".parameter set ?#{index + 1} #{value}" }
      [".parameter clear", *binds, resource.sql_for(action) + ";", ("SELECT changes();" unless action == :read)].compact
    end
    original = %w[Nora Scout Operations 42]
    updated = %w[Nora Scout Dispatch 37]
    commands = [
      "CREATE TABLE crew_members(id INTEGER PRIMARY KEY, name TEXT COLLATE NOCASE NOT NULL, role TEXT NOT NULL, department TEXT NOT NULL, hours INTEGER NOT NULL);",
      *run.call(:create, *original),
      *run.call(:read),
      *run.call(:update, *updated, 1, *original),
      *run.call(:update, *original, 1, *original),
      *run.call(:delete, 1, *original),
      *run.call(:delete, 1, "nora", *updated.drop(1)),
      *run.call(:read),
      *run.call(:delete, 1, *updated),
      *run.call(:read)
    ]
    output, error, status = Open3.capture3("sqlite3", "-batch", "-bail", ":memory:", stdin_data: commands.join("\n"))
    expected = ["1", "1|Nora|Scout|Operations|42", "1", "0", "0", "0", "1|Nora|Scout|Dispatch|37", "1"]
    raise "CRUD or stale-write check failed: #{output}#{error}" unless status.success? && output.lines(chomp: true) == expected
  end

  # Change only the resource in an isolated checkout. Generated files must
  # drift, regenerate with the extra field and pass a subsequent read-only check.
  def self.extra_field
    Dir.mktmpdir("crew-generators-") do |dir|
      repo = File.expand_path("../..", ROOT)
      %w[examples/crew_roster examples/gpui_roster examples/ratcn_roster
         packages/rustyruby-topcoat/script packages/rustyruby-topcoat/examples
         packages/rustyruby-seaorm/lib lib].each do |folder|
        Dir.glob("#{repo}/#{folder}/**/*.{rb,rs,erb,csv,json}").each do |path|
          target = File.join(dir, path.delete_prefix("#{repo}/"))
          FileUtils.mkdir_p(File.dirname(target))
          FileUtils.cp(path, target)
        end
      end
      declaration = File.join(dir, "examples/crew_roster/resource.rb")
      source = File.read(declaration).sub("    field :hours", "    field :station, :string\n    field :hours")
      File.write(declaration, source.gsub("    seed name:", '    seed station: "Lobby", name:'))
      sync = [RbConfig.ruby, File.join(dir, "examples/crew_roster/sync.rb")]
      raise "drift went undetected" if Open3.capture3(*sync, "--check").last.success?
      [[], ["--check"]].each do |args|
        output, errors, status = Open3.capture3(*sync, *args)
        raise "#{output}#{errors}" unless status.success?
      end
      %w[examples/gpui_roster/app.rb examples/ratcn_roster/app.rb
         packages/rustyruby-topcoat/examples/roster.rb].each do |app|
        code = File.read(File.join(dir, app))
        raise "#{app} missed the new field" unless code.include?("station") && code.include?("Station")
      end
      verify_threshold(dir, declaration, sync)
      verify_rule_changes(dir, declaration, sync)
      verify_layout_change(dir, declaration, sync)
      verify_report_change(dir, declaration, sync)
      verify_restricted_actions(dir, declaration, sync)
    end
  end

  def self.verify_report_change(dir, declaration, sync)
    source = File.read(declaration)
      .sub('report "Shift report"', 'report "Hours by role"')
      .sub("group_by: :department", "group_by: :role")
      .sub("metrics: %i[count hours overtime_hours]", "metrics: %i[hours count]")
    File.write(declaration, source)
    raise "report drift went undetected" if Open3.capture3(*sync, "--check").last.success?
    output, error, status = Open3.capture3(*sync)
    raise "#{output}#{error}" unless status.success?
    %w[examples/gpui_roster examples/ratcn_roster packages/rustyruby-topcoat/examples].each do |folder|
      app = File.read(File.join(dir, folder, folder.end_with?("examples") ? "roster.rb" : "app.rb"))
      raise "#{folder} missed report grouping" unless app.include?("Hours by role") &&
        app.match?(/group_label: "Role"|Group by Role/)
      helpers = Dir.glob("#{dir}/#{folder}/**/*.rs").map { |path| File.read(path) }
      raise "#{folder} missed metric order" unless helpers.any? { |text| text.include?('["Hours", "Members"]') }
    end
  end

  def self.verify_layout_change(dir, declaration, sync)
    storage = %w[schema.rb sample_crew.csv].map { |name| File.join(dir, "examples/gpui_roster", name) }
    before = storage.map { |path| File.binread(path) }
    source = File.read(declaration).sub('title: "Crew Roster"', 'title: "Night Crew"')
      .sub('label: "Search crew"', 'label: "Find member"')
      .sub("table :name, :role, :department, :hours", "table :hours, :department, :role, :name")
      .sub(/      section "Identity".*\n      section "Assignment".*/, <<~LAYOUT.chomp)
        section "Duty", :hours, :department
        section "Profile", :role, :name
      LAYOUT
    File.write(declaration, source)
    raise "layout drift went undetected" if Open3.capture3(*sync, "--check").last.success?
    output, error, status = Open3.capture3(*sync)
    raise "#{output}#{error}" unless status.success?
    raise "layout reordered storage" unless storage.map { |path| File.binread(path) } == before
    %w[examples/gpui_roster/app.rb examples/ratcn_roster/app.rb packages/rustyruby-topcoat/examples/roster.rb].each do |app|
      code = File.read(File.join(dir, app))
      raise "#{app} missed title or search" unless code.include?("Night Crew") && code.include?("Find member")
      raise "#{app} missed section order" unless code.match?(/Duty.*Profile/m)
      raise "#{app} missed column order" unless code.match?(/:hours, :department, :role, :name/)
    end
  end

  def self.verify_screen(resource)
    screen = resource.screen
    raise "wrong screen" unless screen.name == :crew && screen.title == "Crew Roster"
    raise "wrong sections" unless screen.sections.map(&:fields) == [%i[name role], %i[department hours]]
    raise "wrong search" unless screen.search_fields == %i[name role department]
    raise "missing computed details" unless screen.details == %i[overtime_hours overtime]
    report = screen.report
    raise "wrong report" unless report.filter == :overtime && report.group_by == :department &&
      report.metrics == %i[count hours overtime_hours]
    simple = CrewRoster::Screen.new(resource, :simple, title: "Simple")
    raise "report must be opt-in" if simple.report
    invalid = [
      proc { section "One", :name; section "Two", :name },
      proc { table :missing },
      proc { search :hours, label: "Hours" },
      proc { summary :department },
      proc { report "Bad", group_by: :hours, filter: :overtime, metrics: [:count] },
      proc { report "Bad", group_by: :role, filter: :hours, metrics: [:count] },
      proc { report "Bad", group_by: :role, filter: :overtime, metrics: [:department] }
    ]
    invalid.each do |layout|
      begin
        CrewRoster::Screen.new(resource, :invalid, title: "Invalid", &layout)
        raise "accepted an invalid layout"
      rescue ArgumentError
        next
      end
    end
  end

  def self.verify_rule_changes(dir, declaration, sync)
    updated = File.read(declaration).sub("Overtime shift", "Extra shift")
      .sub("Choose a department for overtime.", "Assign a team first.")
    File.write(declaration, updated)
    raise "rule drift undetected" if Open3.capture3(*sync, "--check").last.success?
    output, error, status = Open3.capture3(*sync)
    raise "#{output}#{error}" unless status.success?
    %w[examples/gpui_roster examples/ratcn_roster packages/rustyruby-topcoat/examples].each do |folder|
      sources = Dir.glob("#{dir}/#{folder}/**/*.{rb,rs,json}").map { |path| File.read(path) }
      ["Extra shift", "Assign a team first."].each do |text|
        raise "#{folder} missed #{text}" unless sources.any? { |source| source.include?(text) }
      end
    end
  end

  def self.verify_restricted_actions(dir, declaration, sync)
    source = File.read(declaration).sub(/^    actions :create,.*$/, "    actions :read, :update")
    File.write(declaration, source)
    output, error, status = Open3.capture3(*sync)
    raise "#{output}#{error}" unless status.success?
    desktop = File.read(File.join(dir, "examples/gpui_roster/app.rb"))
    terminal = File.read(File.join(dir, "examples/ratcn_roster/app.rb"))
    web = File.read(File.join(dir, "packages/rustyruby-topcoat/examples/roster.rb"))
    raise "desktop action restriction lost" unless desktop.include?("crud: [:read, :update]") && !desktop.include?("import_csv")
    raise "terminal action restriction lost" unless terminal.include?("on_action('save')") &&
      !terminal.match?(/New member|Delete member|on_action\('new'\)|database\.delete/)
    raise "web action restriction lost" unless web.include?("procedure :save_member") &&
      !web.match?(/:create_member|delete_record|roster_sql :delete/)
  end

  def self.verify_threshold(dir, declaration, sync)
    schema = File.join(dir, "examples/gpui_roster/schema.rb")
    original = File.read(schema)
    File.write(declaration, File.read(declaration).sub("hours - 40", "hours - 35"))
    raise "computed drift undetected" if Open3.capture3(*sync, "--check").last.success?
    output, error, status = Open3.capture3(*sync)
    raise "#{output}#{error}" unless status.success?
    raise "computed field changed SQLite schema" unless File.read(schema) == original
    %w[examples/gpui_roster examples/ratcn_roster packages/rustyruby-topcoat/examples].each do |folder|
      sources = Dir.glob("#{dir}/#{folder}/**/*.{rb,rs}").map { |path| File.read(path) }
      raise "#{folder} missed the new threshold" unless sources.any? { |s| s.include?("hours - 35") || s.include?("checked_sub(35_i64)") }
    end
  end

  def self.verify_computed(resource)
    raise "derived value persisted" if resource.schema_rb.include?("overtime") || resource.csv.include?("overtime")
    highlight = resource.highlights.fetch(0)
    raise "wrong highlight" unless highlight.predicate == :overtime && highlight.tone == :warning
    rule = resource.validations.fetch(0)
    raise "wrong validation target" unless rule.field == :department && rule.inputs == [:hours, :department]
    helpers = (resource.computed_fields + resource.validations).map(&:rust_source).join("\n")
    Dir.mktmpdir("crew-rules-") do |dir|
      program = File.join(dir, "rules.rs")
      binary = File.join(dir, "rules")
      File.write(program, helpers + "\n" + resource.screen.report.rust_source + <<~RUST)
        fn main() {
            for (hours, extra) in [(0, 0), (39, 0), (40, 0), (41, 1), (45, 5)] {
                assert_eq!(overtime_hours(hours), extra);
                assert_eq!(overtime(hours), extra > 0);
                assert_eq!(unassigned_overtime(hours, "  UNASSIGNED "), extra > 0);
                assert!(!unassigned_overtime(hours, "Operations"));
                assert!(roster_includes("all", hours));
                assert_eq!(roster_includes("regular", hours), extra == 0);
                assert_eq!(roster_includes("overtime", hours), extra > 0);
            }
            let rows = vec![("Engineering".into(), 12), ("Operations".into(), 45),
                            ("Design".into(), 7), ("Operations".into(), 42)];
            assert_eq!(roster_report(&rows, true), [
                "Total · Members 4 · Hours 106 · Overtime hours 7",
                "Design · Members 1 · Hours 7 · Overtime hours 0",
                "Engineering · Members 1 · Hours 12 · Overtime hours 0",
                "Operations · Members 2 · Hours 87 · Overtime hours 7",
            ]);
            let overtime_rows: Vec<_> = rows.into_iter().filter(|(_, h)| roster_includes("overtime", *h)).collect();
            assert_eq!(roster_report(&overtime_rows, false), ["Total · Members 2 · Hours 87 · Overtime hours 7"]);
            assert_eq!(roster_report(&[], true), ["Total · Members 0 · Hours 0 · Overtime hours 0"]);
            let large = vec![("A".into(), i64::MAX), ("B".into(), i64::MAX)];
            assert!(roster_report(&large, false)[0].contains("Hours 18446744073709551614"));
        }
      RUST
      system("rustc", "--edition", "2021", "-A", "unused", program, "-o", binary, exception: true)
      system(binary, exception: true)
    end
  end

  def self.verify
    resource = CrewRoster::RESOURCE
    department = resource.fields.find { |field| field.name == :department }
    raise "missing required department" unless department&.required && department.sortable && department.searchable
    raise "invalid sample data" unless CSV.parse(resource.csv, headers: true).map { |row| row["department"] } ==
      resource.rows.map { |row| row.fetch(:department) }
    Dir.mktmpdir("crew roster ") do |dir|
      path = File.join(dir, "old crew.sqlite")
      upgrade(path, success: false)
      raise "created a missing file" if File.exist?(path)
      sqlite(path, <<~SQL)
        CREATE TABLE crew_members(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL,
          role TEXT NOT NULL, hours INTEGER NOT NULL);
        INSERT INTO crew_members VALUES(42,'Renée','Designer',0);
        CREATE TABLE notes(note TEXT);
        INSERT INTO notes VALUES('keep');
      SQL
      upgrade(path, success: true)
      query = "SELECT id,name,role,hours,department FROM crew_members; SELECT note FROM notes; PRAGMA integrity_check;"
      expected = "42|Renée|Designer|0|Unassigned\nkeep\nok\n"
      raise "migration changed stored data" unless sqlite(path, query).b == expected.b
      upgrade(path, success: false)
      raise "second migration modified data" unless sqlite(path, query).b == expected.b
      other = File.join(dir, "other.sqlite")
      sqlite(other, "CREATE TABLE crew_members(id INTEGER PRIMARY KEY, name TEXT, role TEXT, hours TEXT)")
      upgrade(other, success: false)
      raise "unexpected schema altered" if sqlite(other, ".schema").include?("department")
    end
    unless ARGV.include?("--migration-only")
      verify_actions(resource)
      verify_screen(resource)
      verify_computed(resource)
      system(RbConfig.ruby, File.join(ROOT, "sync.rb"), "--check", exception: true)
      extra_field
    end
    puts "Crew resource and explicit SQLite upgrade passed."
  end
end

CrewResourceChecks.verify
