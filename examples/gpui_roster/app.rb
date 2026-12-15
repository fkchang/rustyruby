require 'rustyruby/desktop'

desktop 'Crew Roster' do
  import_csv CrewMember, review_dialog: true

  editor :crew_member, model: CrewMember do
    field :name, required: true
    field :role, required: true
    field :hours, min: 0
    table :name, :role, :hours
  end
end
