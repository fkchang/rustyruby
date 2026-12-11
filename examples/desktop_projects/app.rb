require 'rustyruby/desktop'

desktop "Projects & Tasks" do
  editor :project, model: Project do
    field :name, required: true
    field :description
    actions :save, :revert
  end

  editor :task, model: Task do
    field :title, required: true
    field :project
    field :priority
    field :completed
    actions :save, :revert
  end
end
