# @rbs (Array[Integer]) -> Integer
# @rustyruby borrow: values
def total(values)
  values.sum
end

# @rbs (Hash[String, Integer], String) -> Integer?
def lookup(scores, name)
  scores[name]
end

# @rbs (Hash[Integer, String], Integer) -> bool
def named(records, id)
  !records.fetch(id, "").empty?
end

puts total([])
puts total([2, 3])
puts lookup({}, "Ada") || -1
puts lookup({"Ada" => 0}, "Ada") || -1
puts named({1 => "Ada"}, 1)
