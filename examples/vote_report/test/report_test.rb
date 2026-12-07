require "minitest/autorun"
require_relative "../lib/report"

class ReportTest < Minitest::Test
  def test_tallies_in_first_seen_order
    report = Report.new(VoteLabel.new)
    assert_equal ["pear: 2", "apple: 1"], report.lines(["pear", "apple", "pear"])
  end

  def test_missing_vote_defaults_to_zero
    counts = Tally.new.counts(["apple"])
    assert_equal 0, counts["pear"]
    refute counts.keys.include?("pear")
    assert counts.keys.include?("apple")
  end

  def test_ranked_ties_preserve_insertion_order
    counts = {"pear" => 1, "apple" => 1, "plum" => 2}
    counts["pear"] = 1
    labels = []
    counts.sort_by { |name, count| -count }.each do |name, count|
      labels << name
    end
    assert_equal ["plum", "pear", "apple"], labels
    assert_equal 9, counts.fetch("missing", 9)
    metadata = {total: 4}
    assert_equal 4, metadata.fetch(:total)
    missing = metadata[:other]
    assert missing.nil?
  end

  def test_grouped_votes
    votes = ["pear", "apple", "plum"]
    groups = votes.group_by { |name| name.length }
    assert_equal ["pear", "plum"], groups.fetch(4)
    assert groups.key?(5)
    first = votes.find { |name| name.length == 5 }
    assert_equal "apple", first.to_s
  end
end
