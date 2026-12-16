require 'rustyruby/ratcn'
require 'crew_roster_store'
rust_import 'rusqlite::Roster', as: :Roster

CrewMember = Data.define(:id, :name, :role, :hours)
def actions()
  [button('save', 'Save'), button('revert', 'Revert')]
end

def updated_crew(crew, id, name, role, hours)
  crew.map do |member|
    if member.id == id
      CrewMember.new(id, name, role, hours)
    else
      member
    end
  end
end

def valid_hours(value)
  if value.length > 19 || (value.length == 19 && value > '9223372036854775807')
    false
  else
    amount = value.to_i
    amount >= 0 && "#{amount}" == value
  end
end

Roster.run do |database|
  crew = []
  database.each_member do |member|
    crew << CrewMember.new(member.id, member.name, member.role, member.hours)
  end

  active = ''
  name = ''
  role = ''
  hours = ''
  saved_name = ''
  saved_role = ''
  saved_hours = ''
  status = 'Choose a crew member'

  ratcn_panel do
    table :name, :role, :hours, id: :crew, records: crew, selected: active, numeric: [:hours] do |member_id|
      if !active.empty? && (name != saved_name || role != saved_role || hours != saved_hours)
        status = 'Save or revert before switching'
      else
        crew.each do |member|
          if member.id == member_id
            active = member.id
            name = member.name
            role = member.role
            hours = "#{member.hours}"
            saved_name = name
            saved_role = role
            saved_hours = hours
            status = "Editing #{active}: #{name}"
          end
        end
      end
    end

    text 'Name'
    input :name, value: name, placeholder: 'Crew name'
    text 'Role'
    input :role, value: role, placeholder: 'Crew role'
    text 'Hours'
    input :hours, value: hours, placeholder: 'Whole hours'
    mount actions()
    text status
    text 'Arrows move. Enter edits. S sorts the active column.'

    on_action('save') do
      quantity = hours.strip
      if active.empty?
        status = 'Choose a crew member first'
      elsif name.strip.empty? || role.strip.empty?
        status = 'Name and role are required'
      elsif !valid_hours(quantity)
        status = 'Hours must be a nonnegative whole number'
      else
        amount = quantity.to_i
        error = database.save(active, saved_name, saved_role, saved_hours.to_i, name.strip, role.strip, amount)
        if error.empty?
          crew = updated_crew(crew, active, name.strip, role.strip, amount)
          name = name.strip
          role = role.strip
          hours = "#{amount}"
          saved_name = name
          saved_role = role
          saved_hours = hours
          status = "Saved #{active}: #{name}"
        else
          status = error
        end
      end
    end

    on_action('revert') do
      name = saved_name
      role = saved_role
      hours = saved_hours
      status = 'Draft reverted'
    end
  end.run!
end
