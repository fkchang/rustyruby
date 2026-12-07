require "minitest/autorun"

class CollectionsTest < Minitest::Test
  def test_select_preserves_order_and_leaves_the_input_available
    scores = [95, 70, 80]
    passing = scores.select { |score| score >= 80 }
    passing << 90
    assert_equal [95, 80, 90], passing
    assert_equal [95, 70, 80], scores
  end

  def test_a_default_does_not_insert_a_key
    counts = Hash.new(0)
    ["pear", "apple", "pear"].each { |name| counts[name] += 1 }
    assert_equal 0, counts["plum"]
    assert_equal ["pear", "apple"], counts.keys
    assert_equal 2, counts.fetch("pear")
  end
end
