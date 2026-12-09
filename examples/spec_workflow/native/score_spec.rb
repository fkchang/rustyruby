require "minitest/autorun"
rust_import "score_rules::Rules", as: :RustRules

describe "Hand-written Rust score rules" do
  describe ".adjusted_score" do
    it "adds the bonus before doubling" do
      _(RustRules.adjusted_score(12)).must_equal 30
    end

    it "includes the bonus for a zero score" do
      assert_equal 6, RustRules.adjusted_score(0)
    end
  end
end
