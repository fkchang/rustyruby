require "minitest/autorun"
require_relative "../rules"

describe "Score rules" do
  describe "#adjusted_score" do
    it "adds the bonus before doubling" do
      assert_equal 30, adjusted_score(12)
    end

    it "includes the bonus for a zero score" do
      _(adjusted_score(0)).must_equal 6
    end

    it "does not discard the bonus" do
      _(adjusted_score(12)).wont_equal 24
    end
  end
end
