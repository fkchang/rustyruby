require "minitest/autorun"
require_relative "../lib/team"

class TeamTest < Minitest::Test
  def test_full_week
    time_off = Hash.new(0.0)
    team = Team.new(["Ada", "Cy"], time_off, 0.0)
    assert_equal 80, team.total_hours
    assert_equal 80.0, team.available_hours
    assert_equal 100.0, team.availability_percentage
  end

  def test_partial_holiday_and_fractional_leave
    time_off = Hash.new(0.0)
    time_off["Ada"] = 1.25
    time_off["Cy"] = 0.5
    team = Team.new(["Ada", "Cy"], time_off, 0.5)
    assert_equal 14.0, team.total_time_off
    assert_equal 58.0, team.available_hours
    assert_equal 72.5, team.availability_percentage
  end

  def test_last_entry_wins_and_report_aligns_names
    time_off = Hash.new(0.0)
    time_off["Ada"] = 1.25
    time_off["Ada"] = 0.5
    team = Team.new(["Ada", "Basil", "Cy"], time_off, 1.0)
    expected = ["Total hours:     120 hours",
                "Available hours: 92.0 hours",
                "Availability:    76.67",
                "Breakdown:",
                "      Ada: 28.0 hours",
                "    Basil: 32.0 hours",
                "       Cy: 32.0 hours"]
    assert_equal expected, team.report
  end

  def test_unknown_name_reduces_total_only
    time_off = Hash.new(0.0)
    time_off["Zed"] = 1.0
    team = Team.new(["Ada"], time_off, 0.0)
    assert_equal 32.0, team.available_hours
    assert_equal 40.0, team.member_hours("Ada")
  end
end
