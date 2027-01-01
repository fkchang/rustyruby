require "minitest/autorun"

def present(table, key)
  !table.fetch(key, "").empty?
end

describe "lookup" do
  it "borrows the stored value" do
    table = {1 => "entry"}
    assert_allocations(0) do
      assert present(table, 1)
      refute present(table, 2)
    end
  end
end
