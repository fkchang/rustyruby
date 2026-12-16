# Generated from the shared Crew Roster resource.
require 'rustyruby/ratcn'
require 'crew_roster_store'
require_relative 'crew_member'
rust_import 'rusqlite::Roster', as: :Roster

def actions()
  [button('save', 'Save'), button('revert', 'Revert')]
end

def overtime_hours(hours)
  extra = hours - 40
  extra.positive? ? extra : 0
end

def overtime(hours)
  overtime_hours(hours).positive?
end

def saved_member(id, value_name, value_role, value_department, value_hours)
  CrewMember.new(id, value_name, value_role, value_department, value_hours, overtime_hours(value_hours), overtime(value_hours))
end

def updated_crew(crew, id, value_name, value_role, value_department, value_hours)
  crew.map do |member|
    if member.id == id
      saved_member(id, value_name, value_role, value_department, value_hours)
    else
      member
    end
  end
end

def filtered_crew(crew, query)
  needle = query.strip.downcase
  matches = []
  crew.each do |member|
    if needle.empty? || member.name.downcase.include?(needle) || member.role.downcase.include?(needle) || member.department.downcase.include?(needle)
      matches << saved_member(member.id, member.name, member.role, member.department, member.hours)
    end
  end
  matches
end

def valid_integer(value)
  digits = value.delete_prefix('-')
  limit = '9223372036854775807'
  limit = '9223372036854775808' if value.start_with?('-')
  if digits.length > 19 || (digits.length == 19 && digits > limit)
    false
  else
    "#{value.to_i}" == value
  end
end

Roster.run do |database|
  crew = []
  database.each_member do |member|
    crew << saved_member(member.id, member.name, member.role, member.department, member.hours)
  end
  visible_crew = filtered_crew(crew, '')
  query = ''
  applied_query = ''
  active = ''
  draft_name = ''
  saved_name = ''
  draft_role = ''
  saved_role = ''
  draft_department = ''
  saved_department = ''
  draft_hours = ''
  saved_hours = ''
  status = 'Choose a crew member'

  ratcn_panel do
    table :name, :role, :department, :hours, :overtime_hours, :overtime, id: :crew, records: visible_crew, selected: active, numeric: [:hours, :overtime_hours] do |member_id|
      if !active.empty? && (draft_name != saved_name || draft_role != saved_role || draft_department != saved_department || draft_hours != saved_hours)
        status = 'Save or revert before switching'
      else
        crew.each do |member|
          if member.id == member_id
            active = member.id
            draft_name = member.name
            saved_name = draft_name
            draft_role = member.role
            saved_role = draft_role
            draft_department = member.department
            saved_department = draft_department
            draft_hours = "#{member.hours}"
            saved_hours = draft_hours
            status = "Editing #{active}: #{draft_name}"
          end
        end
      end
    end

    input :search, value: query, placeholder: 'Search crew, then Enter', submit: 'filter'
    text "Name"
    input :name, value: draft_name, placeholder: "Name"
    text "Role"
    input :role, value: draft_role, placeholder: "Role"
    text "Department"
    input :department, value: draft_department, placeholder: "Department"
    text "Hours"
    input :hours, value: draft_hours, placeholder: "Hours"
    mount actions()
    text status

    on_action('filter') do
      applied_query = query
      visible_crew = filtered_crew(crew, applied_query)
    end

    on_action('save') do
      value_name = draft_name.strip
      value_role = draft_role.strip
      value_department = draft_department.strip
      value_hours = draft_hours.strip
      if active.empty?
        status = 'Choose a crew member first'
      elsif value_name.empty?
        status = "Name is required"
      elsif value_role.empty?
        status = "Role is required"
      elsif value_department.empty?
        status = "Department is required"
      elsif !valid_integer(value_hours) || value_hours.to_i < 0
        status = "Hours must be a nonnegative whole number"
      else
        error = database.save(active, saved_name, saved_role, saved_department, saved_hours.to_i, value_name, value_role, value_department, value_hours.to_i)
        if error.empty?
          crew = updated_crew(crew, active, value_name, value_role, value_department, value_hours.to_i)
          visible_crew = filtered_crew(crew, applied_query)
          draft_name = value_name
          saved_name = draft_name
          draft_role = value_role
          saved_role = draft_role
          draft_department = value_department
          saved_department = draft_department
          draft_hours = value_hours
          saved_hours = draft_hours
          status = "Saved #{active}: #{draft_name}"
        else
          status = error
        end
      end
    end

    on_action('revert') do
      draft_name = saved_name
      draft_role = saved_role
      draft_department = saved_department
      draft_hours = saved_hours
      status = 'Draft reverted'
    end
  end.run!
end
