# A row-building implementation of Levenshtein distance over UTF-8 characters.
def distance(left, right)
  a = left.chars
  b = right.chars
  row = [0]
  j = 0
  while j < b.length
    j += 1
    row << j
  end

  i = 0
  while i < a.length
    next_row = [i + 1]
    j = 0
    while j < b.length
      cost = a.fetch(i) == b.fetch(j) ? 0 : 1
      insertion = next_row.fetch(j) + 1
      deletion = row.fetch(j + 1) + 1
      substitution = row.fetch(j) + cost
      best = insertion < deletion ? insertion : deletion
      best = substitution < best ? substitution : best
      next_row << best
      j += 1
    end
    row = next_row
    i += 1
  end
  row.fetch(b.length)
end
