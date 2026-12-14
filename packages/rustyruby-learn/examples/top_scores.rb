scores = [42, 0, 91, 17, 42, -3, 88, 73, 65, 91]
top_scores = scores.filter(&:positive?).uniq.sort.reverse.take(5)

p top_scores
p scores
