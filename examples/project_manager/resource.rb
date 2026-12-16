require_relative "../crew_roster/resource_base"

module ProjectManager
  RESOURCE = CrewRoster::Resource.new("Task", table: "tasks") do
    actions :create, :read, :update, :delete, confirm: [:delete]

    field :title, :string
    field :project, :string
    field :assignee, :string
    field :status, :string
    field :priority, :integer, min: 0

    screen :tasks, title: "Project Manager" do
      search label: "Search tasks"
      table :title, :project, :assignee, :status, :priority
      section "Work", :title, :project
      section "Tracking", :assignee, :status, :priority
    end

    seed title: "Verify clean install", project: "Release", assignee: "Grace", status: "In progress", priority: 1
    seed title: "Write the changelog", project: "Release", assignee: "Ada", status: "Open", priority: 2
    seed title: "Check keyboard navigation", project: "Interface", assignee: "Matz", status: "Open", priority: 10
  end
end
