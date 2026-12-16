require "minitest/autorun"
require "tmpdir"
require "fileutils"
require "open3"
require_relative "../../../examples/crew_roster/resource"
require_relative "../../../examples/project_manager/resource"
require_relative "../script/roster_contract"
require_relative "../lib/rustyruby/topcoat"

class ResourceRendererTest < Minitest::Test
  def test_requiring_only_the_packaged_renderer_needs_no_checkout
    Dir.mktmpdir do |dir|
      %w[roster_contract.rb roster.rb.erb roster_test.rs.erb].each do |file|
        FileUtils.cp(File.join(__dir__, "../script", file), dir)
      end
      code = <<~RUBY
        require_relative "roster_contract"
        abort if defined?(CrewRoster)
        require_relative "project_manager/resource"
        RosterContract.files(ProjectManager::RESOURCE).each { |file, data| File.binwrite(file, data) }
      RUBY
      # Load the shared model API separately, as the resources command does.
      examples = File.expand_path("../../../examples", __dir__)
      %w[crew_roster project_manager].each { |name| FileUtils.mkdir_p(File.join(dir, name)) }
      %w[resource_base computed_field actions screen report].each do |name|
        FileUtils.cp(File.join(examples, "crew_roster", "#{name}.rb"), File.join(dir, "crew_roster"))
      end
      FileUtils.cp(File.join(examples, "project_manager/resource.rb"), File.join(dir, "project_manager"))
      File.write(File.join(dir, "render.rb"), code)
      out, status = Open3.capture2e(RbConfig.ruby, "render.rb", chdir: dir)
      assert status.success?, out
      assert_equal RosterContract.source(ProjectManager::RESOURCE), File.read(File.join(dir, "app.rb"))
      assert File.file?(File.join(dir, "app_test.rs"))
      refute File.exist?(File.join(dir, "app_computed.rs"))
    end
  end

  def test_render_both_resources_with_one_compiler
    crew = RosterContract.files(CrewRoster::RESOURCE)
    tasks = RosterContract.files(ProjectManager::RESOURCE)
    assert_equal %w[app.rb app_computed.rs app_test.rs], crew.keys.sort
    assert_equal %w[app.rb app_test.rs], tasks.keys.sort
    compiler = RustyRuby::Topcoat::Compiler.new
    [false, true].each do |shared|
      roster = compiler.compile(crew.fetch("app.rb"), shared_roster: shared)
      assert_includes roster, "store_create_member"
      assert_includes roster, "computed::roster_report"
      rust = compiler.compile(tasks.fetch("app.rb"), shared_roster: shared)
      refute compiler.uses_computed
      assert_includes rust, 'struct Task'
      assert_includes rust, '#[table = "tasks"]'
      assert_includes rust, "store_create_task"
      assert_includes rust, "store_save_task"
      assert_includes rust, "store_delete_task"
      assert_includes rust, "Task::fields().priority().asc()"
      assert_includes rust, "(&task.title)"
      refute_match(/CrewMember|crew_members|New member|computed::/, rust)
      assert_equal !shared, rust.include?("MigrationFile::new")
    end
  end
end
