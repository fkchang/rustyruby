require "delegate"
require_relative "../../../examples/crew_roster/resource"
require_relative "../script/roster_contract"

# Change only the screen. Storage, actions, computations and rules stay canonical.
class AlternateScreen < SimpleDelegator
  def screen
    CrewRoster::Screen.new(__getobj__, :watch, title: "Watch List") do
      search :department, label: "Find a watch member"
      table :role, :hours, :name, :department
      section "Shift", :hours, :department
      section "Person", :role, :name
      summary :overtime, :overtime_hours
    end
  end
end

puts RosterContract.source(AlternateScreen.new(CrewRoster::RESOURCE)) if $PROGRAM_NAME == __FILE__
