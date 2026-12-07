class Tally
  def counts(votes)
    counts = Hash.new(0)
    votes.each { |vote| counts[vote] += 1 }
    counts
  end
end
