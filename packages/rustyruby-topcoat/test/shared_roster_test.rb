require "minitest/autorun"
require "tmpdir"
require_relative "../lib/rustyruby/topcoat/cli"
require_relative "alternate_screen"

class SharedRosterTest < Minitest::Test
  def test_packaged_starter_matches_resource
    RosterContract.outputs.each do |path, source|
      assert_equal source, File.read(path, encoding: "UTF-8"), "Regenerate with ruby script/roster_contract.rb --write"
    end
  end

  def test_layout_changes_only_presentation
    resource = RosterContract::RESOURCE
    source = RosterContract.source(AlternateScreen.new(resource))
    assert_includes source, 'h2 { "Watch List" }'
    assert_includes source, 'text_input "Find a watch member"'
    assert_includes source, 'fields: [:department]'
    assert_includes source, 'columns: [:role, :hours, :name, :department]'
    [true, false].each do |shared|
      compiler = RustyRuby::Topcoat::Compiler.new
      normal = compiler.compile(RosterContract.source, shared_roster: shared)
      changed = compiler.compile(source, shared_roster: shared)
      assert_equal normal.lines.grep(/MigrationFile::new|ROSTER_|sql::statement|store_save_member|save_member\(_member_id/),
                   changed.lines.grep(/MigrationFile::new|ROSTER_|sql::statement|store_save_member|save_member\(_member_id/)
      assert_equal %w[Shift Person Shift Person], changed.scan(%r{<legend>"(.*?)"</legend>}).flatten
      assert_operator changed.index("data-computed=\"overtime\""), :<, changed.index("data-computed=\"overtime_hours\"")
    end
  end

  def test_legacy_roster_without_screen
    resource = SimpleDelegator.new(RosterContract::RESOURCE)
    def resource.screen = nil
    source = RosterContract.source(resource)
    refute_includes source, "fieldset"
    assert_includes RustyRuby::Topcoat.compile(source), "Crew Roster"
  end

  def test_optional_report_uses_shared_helpers_without_changing_storage
    source = RosterContract.source
    legacy = RosterContract.source(AlternateScreen.new(RosterContract::RESOURCE))
    refute_includes legacy, ".roster_report("
    refute_includes RustyRuby::Topcoat.compile(legacy), "roster_includes"
    [false, true].each do |shared|
      rust = RustyRuby::Topcoat::Compiler.new.compile(source, shared_roster: shared)
      assert_includes rust, "computed::roster_includes(&mode, row.hours)"
      assert_includes rust, "(row.department.clone(), row.hours)"
      assert_includes rust, "computed::roster_report(&report_rows, _grouped.get())"
      assert_operator rust.index("computed::roster_includes"), :<, rust.index("computed::roster_report")
      assert_operator rust.index("computed::roster_report"), :<, rust.index("for member in &matches")
    end
    ["group_by: :hours", "group_by: :unknown"].each do |invalid|
      assert_raises(ArgumentError) { RustyRuby::Topcoat.compile(source.sub("group_by: :department", invalid)) }
    end
    assert_raises(ArgumentError) { RustyRuby::Topcoat.compile(source.sub(".roster_report(", ".limit(2).roster_report(")) }
  end

  def test_invalid_field_grouping_is_rejected
    source = RosterContract.source
    ['text_field :missing', 'text_field :name'].each do |replacement|
      assert_raises(ArgumentError) { RustyRuby::Topcoat.compile(source.sub("text_field :hours", replacement)) }
    end
    assert_raises(ArgumentError) { RustyRuby::Topcoat.compile(source.sub("columns: [:name", "columns: [:hours")) }
    assert_raises(ArgumentError) { RustyRuby::Topcoat.compile(source.sub("fields: [:name", "fields: [:hours")) }
  end

  def test_computed_fields_only_affect_the_rendered_view
    source = RosterContract.source
    plain = source.lines.reject { |line| line.include?("computed_value") }.join
    [false, true].each do |shared|
      compiler = RustyRuby::Topcoat::Compiler.new
      rust = compiler.compile(source, shared_roster: shared)
      assert compiler.uses_computed
      RosterContract::RESOURCE.computed_fields.each do |field|
        assert_includes rust, "computed::#{field.name}(member.hours)"
        assert_includes File.read(RosterContract::HELPERS, encoding: "UTF-8"), field.rust_source.rstrip
      end
      without = compiler.compile(plain, shared_roster: shared)
      assert compiler.uses_computed, "validation still needs the compiled module"
      sql = /MigrationFile::new|const ROSTER_|sql::statement|toasty::update!/
      assert_equal without.lines.grep(sql), rust.lines.grep(sql)
      assert_equal without.lines.grep(/<input/), rust.lines.grep(/<input/)
    end
    assert_raises(ArgumentError) { RustyRuby::Topcoat.compile(source.sub("member.hours", "member.name")) }
    assert_raises(ArgumentError) { RustyRuby::Topcoat.compile(source.sub("computed_value :overtime_hours", "computed_value :hours")) }
  end

  def test_rules_use_compiled_helpers_and_only_stored_arguments
    source = RosterContract.source
    resource = RosterContract::RESOURCE
    functions = resource.computed_fields + resource.validations + [resource.screen.report].compact
    assert_equal functions.map { |f| f.rust_source.rstrip }.join("\n\n") + "\n",
                 File.read(RosterContract::HELPERS, encoding: "UTF-8")
    [false, true].each do |shared|
      rust = RustyRuby::Topcoat::Compiler.new.compile(source, shared_roster: shared)
      assert_includes rust, 'if _result_overtime { <span class="record-warning">"Overtime shift"'
      rule = resource.validations.first
      args = rule.inputs.map do |key|
        index = resource.fields.index { |f| f.name == key }
        index.zero? ? "submitted" : "submitted_#{index}"
      end
      %w[create save].each do |action|
        body = rust.split("async fn store_#{action}_member", 2).last.split("let changed =", 2).first
        assert_includes body, "if computed::#{rule.name}(#{args.join(', ')})"
        assert_includes body, rule.message
      end
    end
    assert_raises(ArgumentError) { RustyRuby::Topcoat.compile(source.sub("inputs: [:hours", "inputs: [:overtime")) }
    assert_raises(ArgumentError) { RustyRuby::Topcoat.compile(source.sub(":overtime, :boolean", ":overtime, :integer")) }
  end

  def test_new_required_text_field_flows_from_resource_to_both_backends
    original = RosterContract::RESOURCE
    resource = CrewRoster::Resource.new(original.model, table: original.table) do
      original.fields.each do |column|
        field column.name, column.type, **column.to_h.except(:name, :type)
      end
      field :station, :string, label: "Duty station"
      original.rows.each { |row| seed **row.except(:id), station: "Bridge" }
    end
    source = RosterContract.source(resource)
    assert_includes source, 'text_field :station, "Duty station"'
    assert_includes source, 'station: "Bridge"'
    compiler = RustyRuby::Topcoat::Compiler.new
    normal = compiler.compile(source)
    refute_includes normal, "computed.rs"
    assert_includes normal, "search_station: String"
    shared = compiler.compile(source, shared_roster: true)
    assert_includes shared, "Station is required."
    assert_includes shared, "CrewMember::fields().station().like_with_escape"
    assert_includes shared, "CrewMember::fields().station().asc()"
    index = original.fields.length
    assert_includes shared, "baseline_#{index}.set(original_#{index}.clone())"
    assert_includes shared, "name='station'"
    assert_includes shared, "COLLATE BINARY"
    assert_includes shared, "_before_#{index}"
  end

  def test_only_declared_actions_get_controls_and_handlers
    resource = CrewRoster::Resource.new("CrewMember", table: "crew_members") do
      field :name, :string
      field :hours, :integer, min: 0
      seed name: "Ada", hours: 12
    end
    [false, true].each do |shared|
      compiler = RustyRuby::Topcoat::Compiler.new
      rust = compiler.compile(RosterContract.source(resource), shared_roster: shared)
      assert_includes rust, "store_save_member"
      %w[create_member delete_member].each { |name| refute_includes rust, name }
      refute_includes rust, "New member"
      refute_includes rust, "Confirm delete"
    end
    source = RosterContract.source
    %i[create update delete].each do |action|
      assert_includes source, RosterContract::RESOURCE.sql_for(action).dump
    end
    assert_raises(ArgumentError) { RustyRuby::Topcoat.compile(source.sub("confirm: true", "confirm: false")) }
  end

  def test_only_the_explicit_roster_uses_external_storage
    path = RosterContract::SOURCE
    normal = RustyRuby::Topcoat::Project.new(path).source
    assert_includes normal, "MigrationFile::new"
    assert_includes normal, "search_role: String"
    shared = RustyRuby::Topcoat::Project.new(path, database: "/tmp/unused.sqlite").source
    assert_includes shared, 'include!("shared_roster.rs")'
    assert_includes shared, "#[key] id: i64"
    refute_includes shared, "#[auto]"
    assert_includes shared, "CrewMember::fields().role().like_with_escape"
    assert_includes shared, "store_save_member"
    refute_includes shared, "search_name"
    refute_includes shared, "search_role"
    refute_includes shared, "MigrationFile"
    refute_includes shared, "MigrationSet"
    refute_includes shared, "/tmp/unused.sqlite"
  end

  def test_cli_refuses_missing_relative_duplicate_and_non_roster_inputs
    Dir.mktmpdir do |dir|
      file = File.join(dir, "existing crew.sqlite")
      File.write(file, "")
      missing = File.join(dir, "missing.sqlite")
      library = File.expand_path("../examples/library.rb", __dir__)
      [[RosterContract::SOURCE, "--database", "relative.sqlite"],
       ["--database", missing, RosterContract::SOURCE],
       [RosterContract::SOURCE, "--database", file, "--database", file],
       [library, "--database", file]].each do |args|
        assert_raises(ArgumentError) { RustyRuby::Topcoat::CLI.call(["run", *args]) }
      end
      refute File.exist?(missing)
      assert_empty File.read(file)
    end
  end
end
