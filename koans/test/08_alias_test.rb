require "minitest/autorun"

class AliasTest < Minitest::Test
  def test_two_names_can_refer_to_the_same_mutable_array
    jobs = ["admin"]
    queue = jobs
    queue << "billing"
    assert_equal ["admin", "billing"], jobs
  end

  def test_reassignment_detaches_one_name
    original = [1]
    copy = original
    third = copy
    original << 2
    copy = [3]
    third << 4
    assert_equal [1, 2, 4], original
    assert_equal [3], copy
  end
end
