require_relative "lib/report"

Report.new(VoteLabel.new).lines(ARGV).each { |line| puts line }
