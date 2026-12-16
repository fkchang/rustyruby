require "minitest/autorun"
require "tmpdir"
require_relative "../lib/rustyruby/topcoat/cli"
require_relative "../script/roster_contract"

class SharedRosterTest < Minitest::Test
  def test_packaged_model_and_seed_match_gpui
    assert File.read(RosterContract::SOURCE).start_with?(RosterContract.model),
      "Regenerate with ruby script/roster_contract.rb --write"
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
    assert_includes shared, "save_shared_member"
    refute_includes shared, "search_name"
    refute_includes shared, "search_role"
    refute_includes shared, "MigrationFile"
    refute_includes shared, "INSERT INTO"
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
