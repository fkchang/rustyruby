require 'rustyruby/desktop'

desktop 'Project Desk' do
  import_csv Task, progress: :progress, spinner: :spinner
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
    field :priority, min: 1, max: 5
    field :due_on, as: :date_picker
    table :title, :project, :status, :priority, :due_on
    actions :save, :revert
  end
end
