# Generated from the shared resource.
require 'rustyruby/ratcn'
require 'crew_roster_store'
require_relative "crew_member"
rust_import 'rusqlite::Roster', as: :Roster

def actions()
  [button('save', 'Save'), button('revert', 'Revert'), button('new', "New member"), button('delete', "Delete member")]
end

def report_controls(mode, grouped)
  [checkbox('report_all', 'All', mode == 'all'), checkbox('report_overtime', "Overtime", mode == 'overtime'), checkbox('report_regular', 'Regular', mode == 'regular'), checkbox('report_group', "Group by Department", grouped)]
end

def report_text(records, grouped)
  lines = ''
  Roster.collect_report do |rows|
    records.each do |record|
      rows.add(record.department, record.hours)
    end
    lines = rows.summary(grouped)
  end
  lines
end

def overtime_hours(hours)
  extra = hours - 40
  extra.positive? ? extra : 0
end

def overtime(hours)
  overtime_hours(hours).positive?
end

def unassigned_overtime(hours, department)
  overtime(hours) && department.strip.downcase == "unassigned"
end

def selected_warning(active, hours)
  message = ''
  if !active.empty?
    if overtime(hours.to_i)
      message = "#{message} " + "Warning: Overtime shift"
    end
  end
  message.strip
end

def saved_details(active, hours)
  if active.empty?
    'Saved details'
  else
    "Saved details" + '  ' + "Overtime hours: " + "#{overtime_hours(hours.to_i)}" + '  ' + "Overtime: " + "#{overtime(hours.to_i)}"
  end
end

def saved_record(id, value_name, value_role, value_department, value_hours)
  CrewMember.new(id, value_name, value_role, value_department, value_hours, overtime_hours(value_hours), overtime(value_hours))
end

def with_record(records, new_record)
  result = filtered_records(records, '', 'all')
  result << new_record
  result
end

def updated_records(records, id, value_name, value_role, value_department, value_hours)
  records.map do |record|
    if record.id == id
      saved_record(id, value_name, value_role, value_department, value_hours)
    else
      record
    end
  end
end

def without_record(records, id)
  remaining = []
  records.each do |record|
    if record.id != id
      remaining << saved_record(record.id, record.name, record.role, record.department, record.hours)
    end
  end
  remaining
end

def filtered_records(records, query, report_mode)
  needle = query.strip.downcase
  matches = []
  records.each do |record|
    if Roster.report_includes(report_mode, record.hours) && (needle.empty? || record.name.downcase.include?(needle) || record.role.downcase.include?(needle) || record.department.downcase.include?(needle))
      matches << saved_record(record.id, record.name, record.role, record.department, record.hours)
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
  loaded_records = []
  database.each_record do |record|
    loaded_records << saved_record(record.id, record.name, record.role, record.department, record.hours)
  end
  records = filtered_records(loaded_records, '', 'all')
  report_mode = 'all'
  report_grouped = false
  visible_records = filtered_records(records, '', 'all')
  query = ''
  applied_query = ''
  active = ''
  creating = false
  delete_target = "Choose a saved crew member first."
  draft_name = ''
  saved_name = ''
  draft_role = ''
  saved_role = ''
  draft_department = ''
  saved_department = ''
  draft_hours = ''
  saved_hours = ''
  status = "Choose a crew member"

  ratcn_panel do
    text "Crew Roster  |  Shift report below (Tab)"
    table :name, :role, :department, :hours, id: :crew, records: visible_records, selected: active, numeric: [:hours] do |record_id|
      if (!active.empty? || creating) && (draft_name != saved_name || draft_role != saved_role || draft_department != saved_department || draft_hours != saved_hours)
        status = 'Save or revert before switching'
      else
        records.each do |record|
          if record.id == record_id
            active = record.id
            creating = false
            draft_name = record.name
            saved_name = draft_name
            draft_role = record.role
            saved_role = draft_role
            draft_department = record.department
            saved_department = draft_department
            draft_hours = "#{record.hours}"
            saved_hours = draft_hours
            delete_target = "Delete #{saved_name} (ID #{active})?"
            status = "Editing #{active}: #{draft_name}"
          end
        end
      end
    end

    text "Search crew"
    input :search, value: query, placeholder: "Type and press Enter", submit: 'filter'
    text "-- Identity --"
    text "Name"
    input :name, value: draft_name, placeholder: "Name"
    text "Role"
    input :role, value: draft_role, placeholder: "Role"
    text "-- Assignment --"
    text "Department"
    input :department, value: draft_department, placeholder: "Department"
    text "Hours"
    input :hours, value: draft_hours, placeholder: "Hours"
    mount actions()
    text status
    text saved_details(active, saved_hours)
    text selected_warning(active, saved_hours)
    text "Shift report"
    mount report_controls(report_mode, report_grouped)
    text_lines report_text(visible_records, report_grouped)
    confirm_dialog :removal, on: 'delete', title: "Delete crew member?", description: delete_target

    on_action('filter') do
      applied_query = query
      visible_records.clear
      filtered_records(records, applied_query, report_mode).each do |visible_record|
        visible_records << visible_record
      end
    end

    on_action('report_all') do
      report_mode = "all"
      visible_records.clear
      filtered_records(records, applied_query, report_mode).each do |visible_record|
        visible_records << visible_record
      end
    end

    on_action('report_overtime') do
      report_mode = "overtime"
      visible_records.clear
      filtered_records(records, applied_query, report_mode).each do |visible_record|
        visible_records << visible_record
      end
    end

    on_action('report_regular') do
      report_mode = "regular"
      visible_records.clear
      filtered_records(records, applied_query, report_mode).each do |visible_record|
        visible_records << visible_record
      end
    end

    on_action('report_group') do
      report_grouped = !report_grouped
    end

    on_action('new') do
      if (!active.empty? || creating) && (draft_name != saved_name || draft_role != saved_role || draft_department != saved_department || draft_hours != saved_hours)
        status = 'Save or revert before switching'
      else
        keep_initial_values = active.empty? && !creating
        active = ''
        creating = true
        delete_target = "Choose a saved crew member first."
        draft_name = '' unless keep_initial_values
        saved_name = ''
        draft_role = '' unless keep_initial_values
        saved_role = ''
        draft_department = '' unless keep_initial_values
        saved_department = ''
        draft_hours = '' unless keep_initial_values
        saved_hours = ''
        status = "Creating crew member"
      end
    end

    on_action('save') do
      value_name = draft_name.strip
      value_role = draft_role.strip
      value_department = draft_department.strip
      value_hours = draft_hours.strip
      if active.empty? && !creating
        status = "Choose a crew member first"
      elsif value_name.empty?
        status = "Name is required"
      elsif value_role.empty?
        status = "Role is required"
      elsif value_department.empty?
        status = "Department is required"
      elsif !valid_integer(value_hours) || value_hours.to_i < 0
        status = "Hours must be a nonnegative whole number"
      elsif unassigned_overtime(value_hours.to_i, value_department)
        status = "Choose a department for overtime."
      else
        created = creating
        error = ''
        if creating
          result = database.create(value_name, value_role, value_department, value_hours.to_i)
          error = result.error
          active = result.id if error.empty?
        else
          error = database.save(active, saved_name, saved_role, saved_department, saved_hours.to_i, value_name, value_role, value_department, value_hours.to_i)
        end
        if error.empty?
          if created
            records = with_record(records, saved_record(active, value_name, value_role, value_department, value_hours.to_i))
          else
            records = updated_records(records, active, value_name, value_role, value_department, value_hours.to_i)
          end
          creating = false
          visible_records.clear
          filtered_records(records, applied_query, report_mode).each do |visible_record|
            visible_records << visible_record
          end
          draft_name = value_name
          saved_name = draft_name
          draft_role = value_role
          saved_role = draft_role
          draft_department = value_department
          saved_department = draft_department
          draft_hours = value_hours
          saved_hours = draft_hours
          delete_target = "Delete #{saved_name} (ID #{active})?"
          status = "Created #{active}: #{draft_name}" if created
          status = "Saved #{active}: #{draft_name}" unless created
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

    on_action('removal.cancel') { status = 'Deletion cancelled' }
    on_action('removal.confirm') do
      if active.empty?
        status = "Choose a saved crew member first"
      elsif draft_name != saved_name || draft_role != saved_role || draft_department != saved_department || draft_hours != saved_hours
        status = 'Save or revert before deleting'
      else
        error = database.delete(active, saved_name, saved_role, saved_department, saved_hours.to_i)
        if error.empty?
          status = "Deleted #{active}: #{saved_name}"
          records = without_record(records, active)
          visible_records.clear
          filtered_records(records, applied_query, report_mode).each do |visible_record|
            visible_records << visible_record
          end
          active = ''
          delete_target = "Choose a saved crew member first."
          draft_name = ''
          saved_name = ''
          draft_role = ''
          saved_role = ''
          draft_department = ''
          saved_department = ''
          draft_hours = ''
          saved_hours = ''
        else
          status = error
        end
      end
    end
  end.run!
end
