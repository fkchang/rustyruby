# Generated from the shared CrewMember resource.
class CrewMember < ApplicationRecord
  resource_table :crew_members
  attribute :name, :string
  attribute :role, :string
  attribute :department, :string
  attribute :hours, :nonnegative_integer
  validates :name, presence: true
  validates :role, presence: true
  validates :department, presence: true
  roster_validation :unassigned_overtime, field: :department, message: "Choose a department for overtime.", inputs: [:hours, :department]
  searchable :name, :role, :department

  roster_sql :create, "INSERT INTO \"crew_members\" (\"name\", \"role\", \"department\", \"hours\") VALUES (?, ?, ?, ?)"
  roster_sql :update, "UPDATE \"crew_members\" SET \"name\" = ?, \"role\" = ?, \"department\" = ?, \"hours\" = ? WHERE \"id\" = ? AND \"name\" COLLATE BINARY = ? AND \"role\" COLLATE BINARY = ? AND \"department\" COLLATE BINARY = ? AND \"hours\" = ?"
  roster_sql :delete, "DELETE FROM \"crew_members\" WHERE \"id\" = ? AND \"name\" COLLATE BINARY = ? AND \"role\" COLLATE BINARY = ? AND \"department\" COLLATE BINARY = ? AND \"hours\" = ?"

  seed id: 1, name: "Ada", role: "Engineer", department: "Engineering", hours: 12
  seed id: 2, name: "Grace", role: "Captain", department: "Operations", hours: 2
  seed id: 3, name: "Matz", role: "Designer", department: "Design", hours: 7
end

procedure :create_member, name: String, role: String, department: String, hours: String do
  CrewMember.create(name:, role:, department:, hours:)
end

procedure :save_member, id: Integer, name: String, role: String, department: String, hours: String do
  CrewMember.find(id).update(name:, role:, department:, hours:)
end

component :resource_screen do
  query = signal("")
  section(id: "roster", class: "screen-crew") do
    h2 { "Crew Roster" }
    text_input "Search crew", bind: query
    members(query:)
  end
end

fragment :members, query: String do
  form_for :create_member do
    fieldset "Identity" do
      text_field :name, "Name"
      text_field :role, "Role"
    end
    fieldset "Assignment" do
      text_field :department, "Department"
      text_field :hours, "Hours"
    end
    submit "Add member"
  end

  CrewMember.search(query, fields: [:name, :role, :department]).sortable(name: :asc, role: :asc, department: :asc, hours: :asc).roster_report(title: "Shift report", group_by: :department, group_label: "Department", filter_label: "Overtime", input: :hours).each do |member|
    row key: member.id do
      form_for :save_member, record: member, columns: [:name, :role, :department, :hours] do
        fieldset "Identity" do
          text_field :name, "Name"
          text_field :role, "Role"
        end
        fieldset "Assignment" do
          text_field :department, "Department"
          text_field :hours, "Hours"
        end
        submit "Save"
      end
      computed_value :overtime_hours, :integer, "Overtime hours", member.hours
      computed_value :overtime, :boolean, "Overtime", member.hours, warning: "Overtime shift"
      delete_record member, confirm: true, label: :name
    end
  end
end

page "/" do
  main { resource_screen }
end
