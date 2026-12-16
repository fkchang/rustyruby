require_relative "resource_base"

module CrewRoster
  RESOURCE = Resource.new("CrewMember", table: "crew_members") do
    actions :create, :read, :update, :delete, confirm: [:delete]

    field :name, :string
    field :role, :string
    field :department, :string
    field :hours, :integer, min: 0

    computed :overtime_hours, :integer, label: "Overtime hours" do |hours|
      extra = hours - 40
      extra.positive? ? extra : 0
    end

    computed :overtime, :boolean, label: "Overtime" do |hours|
      overtime_hours(hours).positive?
    end

    highlight :overtime, label: "Overtime shift", tone: :warning

    invalid_if :unassigned_overtime, field: :department, message: "Choose a department for overtime." do |hours, department|
      overtime(hours) && department.strip.downcase == "unassigned"
    end

    screen :crew, title: "Crew Roster" do
      search label: "Search crew"
      table :name, :role, :department, :hours
      section "Identity", :name, :role
      section "Assignment", :department, :hours
      summary
      report "Shift report", filter: :overtime, group_by: :department, metrics: %i[count hours overtime_hours]
    end

    seed name: "Ada", role: "Engineer", department: "Engineering", hours: 12
    seed name: "Grace", role: "Captain", department: "Operations", hours: 2
    seed name: "Matz", role: "Designer", department: "Design", hours: 7
  end
end
