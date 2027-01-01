def normalize(values)
  values.uniq.sort.join(",")
end

STDIN.each_line.with_index(1) do |line, _number|
  values = line.chomp.split(",").map { |field| field.to_i }
  puts normalize(values)
end
