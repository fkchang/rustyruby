def replace_and_read(left, right, value)
  previous = right.fetch(0)
  left[0] = value
  yield previous
end
