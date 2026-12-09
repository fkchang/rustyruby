def bonus_for(score)
  bonus = score + 3
  bonus
end

def adjusted_score(score)
  adjusted = bonus_for(score)
  total = adjusted * 2
  total
end
