require "minitest/autorun"

def enabled(flags, key)
  value = flags[key]
  if value
    "on"
  else
    "off"
  end
end

class OptionalValuesTest < Minitest::Test
  def test_false_is_present_and_falsey
    flags = {"verbose" => false, "color" => true}
    flag = flags["verbose"]
    refute flag.nil?
    state = "on"
    state = "off" unless flag
    assert_equal "off", state
    assert_equal "off", enabled(flags, "verbose")
    assert_equal "off", enabled(flags, "missing")
    assert_equal "on", enabled(flags, "color")
  end

  def test_zero_is_truthy
    numbers = {"zero" => 0}
    value = numbers["zero"]
    label = value ? "present" : "missing"
    assert_equal "present", label
  end
end
