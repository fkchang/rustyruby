require "minitest/autorun"
require "tmpdir"
require_relative "../../lib/rustyruby/commands"

class GpuiDslTest < Minitest::Test
  PLUGIN = File.join(__dir__, 'binding.rb')
  APP = File.read(File.join(__dir__, 'app.rb'))

  def compile(source)
    Dir.mktmpdir('gpui-dsl') do |dir|
      path = File.join(dir, 'app.rb')
      File.write(path, source)
      RustyRuby::Commands.program(path, plugins: [PLUGIN])
    end
  end

  def test_example_lowers_through_real_compiler
    compile(APP)
  end

  def test_rejects_unknown_binding
    assert_diagnostic(APP.sub('input :name', 'input :missing'), 'missing must be string state')
  end

  def test_rejects_state_type_change
    assert_diagnostic(APP.sub('@saved_name = @name', '@saved_name = true'), "assignment changes saved_name's type")
  end

  def test_rejects_unknown_action
    assert_diagnostic(APP.sub('button :save', 'button :missing'), 'unknown action missing')
  end

  def test_rejects_duplicate_state
    assert_diagnostic(APP.sub('state :notifications, true', 'state :name, true'), 'duplicate declaration name')
  end

  def test_rejects_nonboolean_enablement
    assert_diagnostic(APP.sub('!@selected.empty?', '@selected'), 'expected a boolean condition')
  end

  def test_rejects_effects_in_view
    assert_diagnostic(APP.sub('text "Your profile"', '@name = "Changed"'), 'view expects component declarations')
  end

  def test_rejects_unknown_configuration
    assert_diagnostic(APP.sub('input :name', 'input :name, mystery: true'), 'unsupported or duplicate option mystery')
  end

  private

  def assert_diagnostic(source, message)
    error = assert_raises(RustyRuby::Unsupported) { compile(source) }
    assert_match(/app\.rb:\d+:/, error.message)
    assert_includes(error.message, message)
  end
end
