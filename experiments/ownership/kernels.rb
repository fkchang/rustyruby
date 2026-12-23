# @rbs (Integer, Integer) -> Integer
def add(a, b)
  a + b
end

# @rbs (Array[Integer]) -> Integer
def total(values)
  values.sum
end

# @rbs (String) -> bool
def matches(text)
  text.start_with?("log")
end

# @rbs (Integer) -> Integer
def scratch(n)
  counts = {0 => 0}
  n.times do |i|
    key = i % 16
    counts[key] = counts.fetch(key, 0) + 1
  end
  counts.fetch(0, 0)
end

puts add(3, 4)
puts total([1, 2, 3])
puts matches("logger")
puts scratch(100)

# @rbs (Hash[Integer, String], Integer) -> bool
def present(table, key)
  !table.fetch(key, "").empty?
end

puts present({1 => "entry"}, 1)
