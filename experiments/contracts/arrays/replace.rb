def replace_and_read(left, right, value)
  left[0] = value
  yield right.fetch(0)
end
