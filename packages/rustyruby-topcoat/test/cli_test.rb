require "minitest/autorun"
require "tmpdir"
require_relative "../lib/rustyruby/topcoat/cli"

class TopcoatCLITest < Minitest::Test
  CLI = RustyRuby::Topcoat::CLI

  def test_starters_are_editable_and_do_not_overwrite_existing_directories
    Dir.mktmpdir do |dir|
      {"tasks" => "Task", "library" => "Book", "roster" => "CrewMember"}.each do |name, model|
        root = File.join(dir, "new #{name}")
        capture_io { CLI.call(["new", root, "--example", name]) }
        file = File.join(root, "app.rb")
        source, = capture_io { CLI.call(["emit", file]) }
        assert_includes source, "struct #{model}"
        assert File.file?(File.join(root, "style.css"))
        assert File.file?(File.join(root, "app_test.rs"))
        helper = File.join(root, "app_computed.rs")
        if name == "roster"
          assert_equal File.read(File.join(__dir__, "../examples/roster_computed.rs")), File.read(helper)
          File.rename(helper, "#{helper}.saved")
          assert_raises(ArgumentError) { CLI.call(["emit", file]) }
        else
          refute File.exist?(helper)
        end
        refute File.exist?(File.join(root, ".rustyruby"))
        File.write(file, "edited")
        assert_raises(Errno::EEXIST) { CLI.call(["new", root]) }
        assert_equal "edited", File.read(file)
      end
    end
  end

  def test_invalid_source_reports_the_input_file
    Dir.mktmpdir do |dir|
      file = File.join(dir, "broken.rb")
      File.write(file, "unknown")
      error = assert_raises(ArgumentError) { CLI.call(["emit", file]) }
      assert_includes error.message, "#{file}: line 1"
    end
  end

  def test_rejects_extra_arguments
    assert_raises(ArgumentError) { CLI.call(%w[build one.rb two.rb]) }
    assert_raises(OptionParser::InvalidArgument) { CLI.call(%w[new demo --example missing]) }
  end
end
