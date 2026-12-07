require "minitest/autorun"

def read_count(text)
  count = Integer(text, 10, exception: false)
  return "invalid" if count.nil?
  "count=#{count}"
end

class ErrorsTest < Minitest::Test
  def test_bad_input_takes_an_explicit_path
    assert_equal "invalid", read_count("3x")
    assert_equal "count=0", read_count("0")
    assert_equal "count=1000", read_count("1_000")
  end
end
