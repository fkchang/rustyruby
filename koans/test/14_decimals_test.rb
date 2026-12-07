require "minitest/autorun"

class DecimalsTest < Minitest::Test
  def test_decimal_prefix
    assert_equal 1.25, "  +1_2.5e-1 days".to_f
    assert_equal 0.0, "unknown".to_f
    assert_equal 0.5, ".5".to_f
    assert_equal 2.0, "2e".to_f
  end

  def test_percentage
    assert_equal 76.67, (92.to_f / 120 * 100).round(2)
    assert_equal "32.0 hours", "#{40 - 0.5 * 16} hours"
    assert_equal 1.01, 1.005.round(2)
    assert_equal -1.01, (-1.005).round(2)
  end

  def test_alignment_counts_characters
    assert_equal "  Zoë", "Zoë".rjust(5)
    assert_equal "Ada", "Ada".rjust(-1)
  end
end
