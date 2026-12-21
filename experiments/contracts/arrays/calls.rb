def shared(seed, value)
  left = [seed]
  right = left
  result = replace_and_read(left, right, value) { |current| current }
  [left.length, left.fetch(0), right.length, right.fetch(0), result]
end

def distinct(seed, other, value)
  left = [seed]
  right = [other]
  result = replace_and_read(left, right, value) { |current| current }
  [left.length, left.fetch(0), right.length, right.fetch(0), result]
end
