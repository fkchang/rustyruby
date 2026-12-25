require "minitest/autorun"
require "tmpdir"
require_relative "../generator"

class RealNativeGeneratorTest < Minitest::Test
  ROOT = File.expand_path("..", __dir__)
  PROJECT = File.expand_path("../..", ROOT)

  def test_counter_uses_rustyruby_compiled_logic_and_screen_dsl
    Dir.mktmpdir do |dir|
      RustyRubyRealNative.generate(dir)
      logic = File.read("#{dir}/app-logic/src/lib.rs")
      ui = File.read("#{dir}/app-ui/src/lib.rs")
      assert_includes logic, "fn rule_increment(mut v_count: i64) -> i64"
      assert_includes logic, "rule_increment(*count)"
      assert_includes logic, "#[derive(uniffi::Record"
      assert_includes ui, "#[rn::screen(logic = Counter)]"
      assert_includes ui, "ui.send(CounterEvent::Increment)"
      assert_includes ui, "ui.send(CounterEvent::Reset)"
      assert_includes ui, 'tabs![tab(counter, "Counter"), tab(tasks, "Tasks")]'
    end
  end

  def test_portable_resource_drives_fields_and_seed_without_modification
    original = File.binread("#{PROJECT}/examples/project_manager/resource.rb")
    Dir.mktmpdir do |dir|
      RustyRubyRealNative.generate(dir)
      logic = File.read("#{dir}/app-logic/src/lib.rs")
      assert_task_seeds(logic)
      assert_includes logic, "pub priority: i64"
      assert_includes logic, "SearchChanged(String)"
      assert_includes logic, "Save"
      assert_includes logic, "priority INTEGER NOT NULL CHECK(priority >= 0)"
      assert_includes logic, 'storage::open_db("rustyruby-project-manager.db", &MIGRATIONS)'
      refute_includes logic, "unwrap_or_else(|_| Connection::open_in_memory()"
      assert_resource_ui(File.read("#{dir}/app-ui/src/lib.rs"))
      assert_equal original, File.binread("#{PROJECT}/examples/project_manager/resource.rb")
    end
  end

  def assert_task_seeds(logic)
    assert_includes logic, '"Verify clean install"'
    assert_includes logic, '"Write the changelog"'
  end

  def assert_resource_ui(ui)
    assert_includes ui, 'ui.title("Project Manager")'
    assert_includes ui, '.placeholder("Search tasks")'
  end

  def test_logic_name_controls_both_crates
    Dir.mktmpdir do |dir|
      source = File.read("#{ROOT}/screen.rb").sub("logic: :Counter", "logic: :Tally")
      File.write("#{dir}/screen.rb", source)
      RustyRubyRealNative.generate(dir, screen_path: "#{dir}/screen.rb")
      ui = File.read("#{dir}/app-ui/src/lib.rs")
      logic = File.read("#{dir}/app-logic/src/lib.rs")
      assert_includes ui, "#[rn::screen(logic = Tally)]"
      assert_includes ui, "ui.send(TallyEvent::Increment)"
      assert_includes logic, "pub struct TallyVm"
      assert_includes logic, "impl Tally {"
      refute_includes ui, "CounterEvent"
    end
  end

  def test_rejects_unsupported_logic_names_before_writing
    Dir.mktmpdir do |dir|
      path = File.join(dir, "screen.rb")
      source = File.read("#{ROOT}/screen.rb")
      %i[Tasks Draft TasksVm TasksEvent Mutex Connection].each do |name|
        File.write(path, source.sub("logic: :Counter", "logic: :#{name}"))
        error = assert_raises(ArgumentError) { RustyRubyRealNative.generate(dir, screen_path: path) }
        assert_match(/invalid counter logic name/, error.message)
        refute File.exist?("#{dir}/app-ui")
      end
    end
  end

  def test_generation_is_repeatable
    Dir.mktmpdir do |dir|
      RustyRubyRealNative.generate(dir)
      before = Dir["#{dir}/**/*"].select { |f| File.file?(f) }.to_h { |f| [f.delete_prefix(dir), File.binread(f)] }
      RustyRubyRealNative.generate(dir)
      assert_equal before, before.keys.to_h { |name| [name, File.binread("#{dir}#{name}")] }
    end
  end

  def test_rejects_overwriting_user_edits
    Dir.mktmpdir do |dir|
      RustyRubyRealNative.generate(dir)
      File.write("#{dir}/app-ui/src/lib.rs", "personal edit\n")
      error = assert_raises(RuntimeError) { RustyRubyRealNative.generate(dir) }
      assert_match(/refusing to overwrite/, error.message)
      assert_equal "personal edit\n", File.read("#{dir}/app-ui/src/lib.rs")
    end
  end
end
