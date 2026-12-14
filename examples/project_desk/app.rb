require 'rustyruby/desktop'

desktop 'Project Desk' do
  import_csv Task, review_dialog: true
  action :new_task, label: 'New task', shortcut: 'primary-n' do
    new_record :task
  end
  menu 'Tasks', actions: [:new_task, :save, :import_csv]
  command_palette shortcut: 'primary-k'
  resizable_panels :records, :editor

  editor :project, model: Project do
    field :name, required: true
    field :description, multiline: true
    table :name
    actions :save, :revert
  end

  editor :task, model: Task do
    field :title, required: true
    field :notes, multiline: true
    field :project, searchable: true
    field :status, options: %w[Planned Active Done]
    field :priority, min: 1, max: 5, tooltip: '1 is highest priority.'
    field :due_on, as: :date_picker
    table :title, :project, :status, :priority, :due_on
    column :status, as: :badge, tones: { Planned: :neutral, Active: :info, Done: :success }
    context_menu actions: [:open_selected]
    empty_state :no_records, title: 'No tasks yet', description: 'Create a task to start planning.', action: :new_task
    actions :save, :revert
  end
end
