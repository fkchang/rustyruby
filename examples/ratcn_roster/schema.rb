class CrewMember
  table :crew_members
  integer :id, primary_key: true
  string :name
  string :role
  string :department
  integer :hours
end
