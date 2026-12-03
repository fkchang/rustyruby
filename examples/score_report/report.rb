require_relative "data"
require_relative "views"

puts ScoreReport.new(qualifying(read_scores)).call
