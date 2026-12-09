require_relative "rules"

Score = Data.define(:name, :value)

def read_scores
  rows = []
  STDIN.each_line.with_index(1) do |line, number|
    parts = line.chomp.split(",", -1)
    if parts.length != 2 || parts.fetch(0).empty?
      warn "line #{number}: invalid row"
      next
    end
    value = Integer(parts.fetch(1), 10, exception: false)
    if value.nil?
      warn "line #{number}: invalid score"
      next
    end
    rows << Score.new(parts.fetch(0), value)
  end
  rows
end

def qualifying(rows)
  rows.select { |row| qualifies?(row.value) }.sort_by { |row| row.name }
end
