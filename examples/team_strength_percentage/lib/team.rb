class Team
  def initialize(members, time_off, holidays)
    @members = members
    @time_off = time_off
    @holidays = holidays
  end

  def total_hours
    @members.length * 40
  end

  def total_time_off
    days = 0.0
    @time_off.values.each { |value| days = days + value }
    days * 8.0
  end

  def available_hours
    total_hours.to_f - total_time_off - @members.length.to_f * @holidays * 8.0
  end

  def availability_percentage
    (available_hours / total_hours.to_f * 100.0).round(2)
  end

  def member_hours(member)
    40.0 - @time_off.fetch(member, 0.0) * 8.0 - @holidays * 8.0
  end

  def name_width
    longest = 0
    @members.each do |member|
      longest = member.length if member.length > longest
    end
    longest + 4
  end

  def report
    lines = ["Total hours:     #{total_hours} hours",
             "Available hours: #{available_hours} hours",
             "Availability:    #{availability_percentage}",
             "Breakdown:"]
    width = name_width
    @members.each do |member|
      lines << "#{member.rjust(width)}: #{member_hours(member)} hours"
    end
    lines
  end
end
