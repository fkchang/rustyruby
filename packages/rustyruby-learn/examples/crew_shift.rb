class Shift
  attr_reader :name
  attr_accessor :hours
  attr_writer :department

  def initialize(name, hours)
    @name = name
    @hours = hours
    @department = "Unassigned"
  end

  def badge
    @badge ||= print_badge
  end

  def print_badge
    puts "Printing badge"
    @name.upcase
  end

  def clock_in
    @hours += 1
  end

  def summary
    "#{badge} / #{@department}: #{@hours} hours"
  end
end

shift = Shift.new("Grace", 39)
crew = shift.tap do |member|
  member.department = "Operations"
  member.hours = 44
end

crew.clock_in
puts shift.summary
puts crew.badge
puts shift.hours.then { |hours| hours - 40 }
