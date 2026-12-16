class CrewMember < ApplicationRecord
  attribute :name, :string
  attribute :role, :string
  attribute :hours, :nonnegative_integer
  validates :name, presence: true
  validates :role, presence: true
  searchable :name, :role

  seed id: 1, name: "Ada", role: "Engineer", hours: 12
  seed id: 2, name: "Grace", role: "Captain", hours: 2
  seed id: 3, name: "Matz", role: "Designer", hours: 7
end

procedure :save_member, id: Integer, name: String, role: String, hours: String do
  CrewMember.find(id).update(name:, role:, hours:)
end

component :roster do
  query = signal("")
  section(id: "roster") do
    h2 { "Crew Roster" }
    text_input "Search by name or role", bind: query
    members(query:)
  end
end

fragment :members, query: String do
  CrewMember.search(query).sortable(name: :asc, role: :asc, hours: :asc).each do |member|
    row key: member.id do
      form_for :save_member, record: member do
        text_field :name, "Name"
        text_field :role, "Role"
        text_field :hours, "Hours"
        submit "Save"
      end
    end
  end
end

page "/" do
  main { roster }
end
