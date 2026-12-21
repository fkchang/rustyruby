contract :replace_and_read do
  ensures "replace the first element" do |before, after, value, result|
    after.left == [value]
  end

  ensures "only a shared array sees the write" do |before, after, value, result|
    after.right == (before.shared? ? after.left : before.right)
  end

  ensures "report the current value" do |before, after, value, result|
    result == after.right.first
  end
end
