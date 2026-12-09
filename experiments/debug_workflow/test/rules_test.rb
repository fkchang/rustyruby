require "minitest/autorun"
require_relative "../rules"

class RulesTest < Minitest::Test
  def test_adjusted_score
    assert_equal 30, adjusted_score(12)
  end

  def test_zero_score
    assert_equal 6, adjusted_score(0)
  end
end
