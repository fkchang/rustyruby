require "minitest/autorun"
require "tmpdir"
require_relative "../../../lib/rustyruby/commands"

class SqliteFormDslTest < Minitest::Test
  APP = File.read(File.join(__dir__, 'app.rb'))
  PLUGIN = File.join(__dir__, 'binding.rb')

  def compile(source)
    Dir.mktmpdir('sqlite-form') do |dir|
      path = File.join(dir, 'app.rb')
      File.write(path, source)
      RustyRuby::Commands.program(path, plugins: [PLUGIN])
    end
  end

  def test_application_compiles
    compile(APP)
  end

  def test_cannot_read_unexposed_fields
    rejects(APP.sub('expose :name, :email, :notifications', 'expose :name, :notifications'), 'expose exactly the model fields')
  end

  def test_cannot_save_values_into_wrong_record
    rejects(APP.sub('from: personal_form.values', 'from: work_form.values'), 'values must come from the tab loaded with this record')
  end

  def test_cannot_silently_omit_a_save
    rejects(APP.sub('save personal, from: personal_form.values', ''), 'submit must save each record exactly once')
  end

  def test_cannot_save_a_record_twice
    rejects(APP.sub('save personal, from: personal_form.values', 'save work, from: work_form.values'), 'submit must save each record exactly once')
  end

  def test_requires_typed_exposed_fields
    rejects(APP.sub('state :notifications, false', 'state :notifications, "yes"'), 'must match schema')
  end

  def test_rejects_unknown_component_reference
    rejects(APP.sub('from: work_form.values', 'from: missing.values'), 'values must come from the tab loaded with this record')
  end

  private

  def rejects(source, message)
    error = assert_raises(RustyRuby::Unsupported) { compile(source) }
    assert_match(/app\.rb:\d+:/, error.message)
    assert_includes(error.message, message)
  end
end
