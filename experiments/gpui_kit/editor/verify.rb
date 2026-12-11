require 'minitest/autorun'
require 'tmpdir'
require_relative 'compiler'

class EditorDslTest < Minitest::Test
  ROOT = File.expand_path('..', __dir__)

  def compile(source, app: 'contacts')
    Dir.mktmpdir('editor-dsl') do |directory|
      path = File.join(directory, 'app.rb')
      File.write(path, source)
      EditorDSL.compile(path, schema_path: File.join(ROOT, app, 'schema.rb'))
    end
  end
  def source(app = 'contacts') = File.read(File.join(ROOT, app, 'app.rb'))

  def test_contacts_lower_to_shared_runtime
    result = compile(source)
    assert_equal ['Contact'], result.definitions.map { |editor| editor.table.model_name }
    assert_equal %w[name email notifications], result.definitions.first.fields.map { |field| field.column.name }
  end
  def test_relationship_is_derived_from_schema
    result = compile(source('projects'), app: 'projects')
    field = result.definitions.last.fields.find { |field| field.column.name == 'project_id' }
    assert_equal 'Reference', field.kind
    assert_equal 'Project', field.target
    assert field.required
  end
  def test_field_labels_are_application_choices
    result = compile(source.sub('field :name, required: true', 'field :name, required: true, label: "Full name"'))
    assert_equal 'Full name', result.definitions.first.fields.first.label
  end
  def test_actions_have_the_conventional_default
    compile(source.sub('actions :save, :revert', ''))
  end
  def test_unknown_model
    reject(source.sub('model: Contact', 'model: Missing'), 'unknown schema model')
  end
  def test_unknown_field
    reject(source.sub('field :email', 'field :missing'), 'unknown field or association')
  end
  def test_omitted_field_is_not_silently_lost
    reject(source.sub('field :notifications, label: "Receive notifications"', ''), 'declare every model field exactly once')
  end
  def test_duplicate_field
    reject(source.sub('field :email, format: :email', 'field :name'), 'declare every model field exactly once')
  end
  def test_invalid_required_option
    reject(source.sub('required: true', 'required: "yes"'), 'required: expects true or false')
  end
  def test_email_validator_rejects_boolean_fields
    reject(source.sub('field :notifications, label: "Receive notifications"', 'field :notifications, format: :email'), 'format: supports :email on text fields')
  end
  def test_unsupported_action
    reject(source.sub('actions :save, :revert', 'actions :save, :delete'), 'supported actions are :save, :revert')
  end
  def test_typo_in_association
    reject(source('projects').sub('field :project', 'field :projecct'), 'unknown field or association', app: 'projects')
  end
  def test_cannot_make_nonnullable_association_optional
    reject(source('projects').sub('field :project', 'field :project, required: false'), 'association is required by the non-null schema', app: 'projects')
  end
  def test_unknown_option
    reject(source.sub('field :name, required: true', 'field :name, magic: true'), 'unsupported or duplicate option magic')
  end

  def project_desk(code = nil)
    example = File.expand_path('../../../examples/project_desk', __dir__)
    code ||= File.read(File.join(example, 'app.rb'))
    Dir.mktmpdir('desktop-parser') do |directory|
      path = File.join(directory, 'app.rb')
      File.write(path, code.sub("require 'rustyruby/desktop'", ''))
      EditorDSL.compile(path, schema_path: File.join(example, 'schema.rb'))
    end
  end

  def test_project_desk_control_metadata
    compiled = project_desk
    project, task = compiled.definitions
    assert_equal 'Textarea', project.fields.find { |f| f.column.name == 'description' }.kind
    priority = task.fields.find { |f| f.column.name == 'priority' }
    assert_equal [1, 5], [priority.min, priority.max]
    assert_equal %w[Planned Active Done], task.fields.find { |f| f.column.name == 'status' }.options
    assert task.fields.find { |f| f.column.name == 'project_id' }.searchable
    assert_equal %w[title project_id status priority due_on], task.columns
  end

  def test_multiline_requires_plain_text
    reject(source.sub('field :notifications, label: "Receive notifications"', 'field :notifications, multiline: true'), 'multiline: needs a plain string field')
  end

  def test_searchable_requires_association
    reject(source.sub('field :name, required: true', 'field :name, searchable: true'), 'searchable: needs an association')
  end

  def test_invalid_numeric_bounds
    reject(source('projects').sub('field :priority', 'field :priority, min: 5, max: 1'), 'min: must not exceed max:', app: 'projects')
  end

  def test_options_are_distinct
    reject(source.sub('field :name, required: true', 'field :name, options: ["one", "one"]'), 'options: must be nonempty, distinct')
  end

  def test_table_columns_must_exist
    reject(source.sub('actions :save, :revert', 'table :missing'), 'unknown table column missing')
  end

  def test_table_columns_cannot_repeat
    reject(source.sub('actions :save, :revert', 'table :name, :name'), 'duplicate table column')
  end

  private
  def reject(code, message, app: 'contacts')
    error = assert_raises(RustyRuby::Unsupported) { compile(code, app: app) }
    assert_match(/app\.rb:\d+:/, error.message)
    assert_includes error.message, message
  end
end
