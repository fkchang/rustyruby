require "minitest/autorun"

class Threshold
  def initialize(minimum)
    @minimum = minimum
  end

  def passes?(score)
    score >= @minimum
  end
end

class Shortlist
  def initialize(rule)
    @rule = rule
  end

  def passing(scores)
    scores.select { |score| @rule.passes?(score) }
  end
end

class CompositionTest < Minitest::Test
  def test_the_caller_chooses_the_rule
    scores = [79, 80, 92]
    assert_equal [80, 92], Shortlist.new(Threshold.new(80)).passing(scores)
    assert_equal [92], Shortlist.new(Threshold.new(90)).passing(scores)
  end
end
