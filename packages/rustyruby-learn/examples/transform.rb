#	A string collection keeps the transformation visible.
words = ["ruby", "rust", "native"]
shouted = words.map { |word| word.upcase }
puts shouted.join(", ")
