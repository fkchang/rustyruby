require "vote_label"
require_relative "tally"

class Report
  def initialize(label)
    @label = label
  end

  def lines(votes)
    counts = Tally.new.counts(votes)
    counts.keys.map { |name| @label.format(name, counts.fetch(name)) }
  end
end
