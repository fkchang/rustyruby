require "minitest/autorun"

class ValuesTest < Minitest::Test
  def test_arithmetic_inside_interpolation
    price = 7
    quantity = 3
    assert_equal "3 items cost 21", "#{quantity} items cost #{price * quantity}"
  end

  def test_characters_and_bytes_can_differ
    assert_equal 4, "café".length
  end
end
