# Cases adapted from strsim 0.11.1; see LICENSE-strsim and README.md.
describe "Levenshtein distance" do
  describe "when no edits are needed" do
    it("returns zero for two empty strings") { assert_equal 0, distance("", "") }
    it("returns zero for identical text") { assert_equal 0, distance("levenshtein", "levenshtein") }
  end

  describe "when one side is empty" do
    it("counts every required insertion") { assert_equal 7, distance("", "sitting") }
    it("counts every required deletion") { assert_equal 6, distance("kitten", "") }
  end

  describe "when text needs several edits" do
    it("finds the minimum edits from kitten to sitting") { assert_equal 3, distance("kitten", "sitting") }
    it("includes spaces and punctuation in the comparison") { assert_equal 5, distance("hello, world", "bye, world") }
    it "handles a longer pair of sentences" do
      a = "The quick brown fox jumped over the angry dog."
      b = "Lorem ipsum dolor sit amet, dicta latine an eam."
      assert_equal 37, distance(a, b)
    end
  end

  describe "when characters occupy multiple UTF-8 bytes" do
    it "counts characters rather than bytes in either direction" do
      assert_equal 3, distance("öঙ香", "abc")
      assert_equal 3, distance("abc", "öঙ香")
    end
  end
end
