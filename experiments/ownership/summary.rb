# Usage: ruby summary.rb samples.csv
rows = ARGF.readlines.drop(1).map { |line| line.chomp.split(",") }
rows.group_by { |kernel, variant, _, _| [kernel, variant] }.each do |(kernel, variant), group|
  values = group.map { |row| Float(row.last) }.sort
  abort "Expected 12 rounds" unless values.size == 12
  printf "%-12s %-10s %9.3f ns  range %.3f..%.3f\n", kernel, variant,
         (values[5] + values[6]) / 2, values.first, values.last
end
