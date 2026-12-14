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
    result = compile(source.sub('actions :save, :revert', '')).program.source
    assert_includes result, 'id: "new_record", label: "New record", shortcut: Some("primary-n")'
    assert_includes result, 'id: "save", label: "Save", shortcut: Some("primary-s")'
    assert_includes result, 'static PALETTE_SPEC: Option<PaletteSpec> = None;'
  end

  def test_model_action_replaces_the_implicit_shortcut
    result = compile(with_action_declarations(<<~RUBY)).program.source
      action :add_contact, label: 'Add contact', shortcut: 'primary-n', enabled: :ready do
        new_record :contact
      end
    RUBY
    assert_includes result, 'id: "new_record", label: "New record", shortcut: None'
    assert_includes result, 'id: "add_contact", label: "Add contact", shortcut: Some("primary-n"), handler: ActionHandler::NewRecord(Some("Contact")), predicate: Some(ActionPredicate::Ready)'
  end

  def test_action_block_requires_one_bounded_intent_with_literal_arguments
    reject(with_action_declarations("action(:other, label: 'Other') { delete_record }"), 'unsupported action handler')
    reject(with_action_declarations("action(:other, label: 'Other') { save; revert }"), 'exactly one supported handler')
    reject(with_action_declarations("action(:other, label: 'Other') { new_record }"), 'new_record expects 1 arguments')
    reject(with_action_declarations("action(:other, label: 'Other') { save true }"), 'save expects 0 arguments')
    reject(with_action_declarations("action(:other, label: 'Other') { new_record :missing }"), 'unknown action editor missing')
    reject(with_action_declarations("action(:other, label: 'Other') { import_csv }"), 'import_csv action requires an import_csv declaration')
  end

  def test_action_validates_predicates_duplicates_and_shortcuts
    reject(with_action_declarations("action(:other, label: 'Other', enabled: :maybe) { save }"), 'unknown action predicate maybe')
    reject(with_action_declarations("action(:other, label: 'Other', enabled: true) { save }"), 'expected a lowercase symbol name')
    reject(with_action_declarations("action(:save, label: 'Other') { save }"), 'action save is reserved')
    reject(with_action_declarations("action(:one, label: 'One') { save }\naction(:one, label: 'Two') { revert }"), 'duplicate action one')
    reject(with_action_declarations("action(:one, label: 'One', shortcut: 'primary-shift-alt-n') { save }\naction(:two, label: 'Two', shortcut: 'primary-alt-shift-n') { revert }"), 'duplicate shortcut primary-alt-shift-n')
    %w[primary-q primary-w primary-v].each do |key|
      reject(with_action_declarations("action(:other, label: 'Other', shortcut: '#{key}') { save }"), "shortcut #{key} is reserved")
    end
    reject(with_action_declarations("action(:other, label: 'Other', shortcut: 'enter') { save }"), 'shortcut: expects primary-')
    reject(with_action_declarations("action(:other, label: 'Other', shortcut: 'primary-k') { save }\ncommand_palette"), 'duplicate shortcut primary-k')
  end

  def test_action_surfaces_validate_references_components_and_row_scope
    reject(with_action_declarations("menu 'Invalid', actions: [:missing]"), 'unknown action missing')
    reject(with_action_declarations("menu 'Invalid', actions: [:save, :save]"), 'nonempty array of distinct action symbols')
    reject(with_action_declarations("menu 'Invalid', actions: [:save], component: :alert"), 'alert is not a menu component')
    reject(with_action_declarations("command_palette component: :dialog"), 'dialog is not a command_palette component')
    reject(source.sub('actions :save, :revert', 'context_menu actions: [:open_selected]'), 'context_menu requires a table')
    code = source.sub('actions :save, :revert', "table :name\n    context_menu actions: [:save]")
    reject(code, 'action save cannot target a record row')
    reject(with_action_declarations("command_palette\ncommand_palette"), 'one command_palette declaration')
  end

  def test_empty_and_resizable_declarations_use_bounded_slots
    default = compile(source).program.source
    assert_includes default, 'const RESIZABLE_COMPONENT: Option<&str> = None;'
    assert_includes default, 'static EMPTY_OVERRIDES: &[EmptyOverride] = &[];'
    desk = project_desk.program.source
    assert_includes desk, 'const RESIZABLE_COMPONENT: Option<&str> = Some("resizable");'
    assert_includes desk, 'model: "Task", state: EmptyKind::NoRecords, component: "empty", title: Some("No tasks yet"), description: Some("Create a task to start planning."), action: Some("new_task")'
    with_results = source.sub('actions :save, :revert', "empty_state :no_results, title: 'Nothing found', action: :clear_search")
    assert_includes compile(with_results).program.source, 'state: EmptyKind::NoResults, component: "empty", title: Some("Nothing found")'
  end

  def test_empty_state_validates_state_text_actions_and_component
    slot = ->(declaration) { source.sub('actions :save, :revert', declaration) }
    reject(slot.call('empty_state :loading'), 'empty_state supports :no_records and :no_results')
    reject(slot.call("empty_state :no_records, title: ''"), 'title: must be a nonempty string')
    reject(slot.call('empty_state :no_results, description: true'), 'expected a literal string')
    reject(slot.call('empty_state :no_results, action: :absent'), 'unknown action absent')
    reject(slot.call('empty_state :no_results, action: :save'), 'no_results action must clear the search')
    reject(slot.call('empty_state :no_records, action: :save'), 'no_records action must create a record for this editor')
    reject(slot.call('empty_state :no_records, component: :alert'), 'empty component')
    reject(slot.call("empty_state :no_records\n    empty_state :no_records"), 'duplicate empty_state no_records')
    code = source('projects').sub('editor :project', "action(:new_task, label: 'New task') { new_record :task }\n  editor :project")
    code = code.sub('actions :save, :revert', 'empty_state :no_records, action: :new_task')
    reject(code, 'no_records action must create a record for this editor', app: 'projects')
  end

  def test_resizable_rejects_bad_slot_orders_options_and_duplicates
    %w[editor records list].each do |slot|
      reject(with_action_declarations("resizable_panels :#{slot}, :records"), 'resizable_panels expects slots :records, :editor in that order')
    end
    reject(with_action_declarations('resizable_panels :records'), 'resizable_panels expects 2 arguments')
    reject(with_action_declarations('resizable_panels :records, :editor, horizontal: true'), 'unsupported or duplicate option horizontal')
    reject(with_action_declarations('resizable_panels :records, :editor, component: :alert'), 'alert is not a resizable component')
    reject(with_action_declarations("resizable_panels :records, :editor\nresizable_panels :records, :editor"), 'one resizable_panels declaration')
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
    assert_equal '1 is highest priority.', priority.tooltip
    assert_equal({component: 'badge', tones: {'Planned' => 'neutral', 'Active' => 'info', 'Done' => 'success'}}, task.column_styles.fetch('status'))
  end

  def test_feedback_and_tooltip_reject_components_of_the_wrong_kind
    code = source.sub('editor :contact', "feedback :progress\n  editor :contact")
    reject(code, 'progress is not a display component')
    code = source.sub('field :name, required: true', 'field :name, required: true, tooltip: "Help", tooltip_component: :badge')
    reject(code, 'badge is not a decorator component')
  end

  def test_feedback_rejects_unknown_components
    reject(source.sub('editor :contact', "feedback :missing\n  editor :contact"), 'unknown display component missing')
  end

  def test_column_requires_a_declared_table_field_and_valid_tone
    code = File.read(File.expand_path('../../../examples/project_desk/app.rb', __dir__))
    assert_includes assert_raises(RustyRuby::Unsupported) { project_desk(code.sub('Done: :success', 'Done: :bad')) }.message,
      'tone must be neutral, info, success, warning or danger'
    assert_includes assert_raises(RustyRuby::Unsupported) { project_desk(code.sub('column :status', 'column :notes')) }.message,
      'column presentation requires a declared table column notes'
  end

  def test_review_dialog_is_opt_in_and_checks_component_kind
    code = source('projects').sub('editor :project', "import_csv Task\n  editor :project")
    assert_includes compile(code, app: 'projects').program.source, 'review_dialog: false'
    reject(code.sub('import_csv Task', 'import_csv Task, review_dialog: true, dialog: :alert'),
      'alert is not a dialog component', app: 'projects')
    reject(code.sub('import_csv Task', 'import_csv Task, dialog: :dialog'),
      'dialog: requires review_dialog: true', app: 'projects')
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
  def with_action_declarations(declarations)
    source.sub('  editor :contact, model: Contact do') { |editor| declarations.lines.map { |line| "  #{line}" }.join.chomp + "\n" + editor }
  end

  def reject(code, message, app: 'contacts')
    error = assert_raises(RustyRuby::Unsupported) { compile(code, app: app) }
    assert_match(/app\.rb:\d+:/, error.message)
    assert_includes error.message, message
  end
end
