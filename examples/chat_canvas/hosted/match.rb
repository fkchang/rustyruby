# RustyRuby filter. One normalized query and candidate per line. Exact
# words win. Fuzzy words pay for gaps between successive matched letters.
def word_cost(word, field)
  if field.include?(word)
    return 0
  end
  letters = word.chars
  matched = 0
  gaps = 0
  field.chars.each do |letter|
    if matched < letters.length
      if letters.fetch(matched) == letter
        matched += 1
      elsif matched > 0
        gaps += 1
      end
    end
  end
  if matched == letters.length
    return 1000 + gaps
  end
  -1
end

def cost(query, field)
  total = 0
  query.split(" ").each do |word|
    score = word_cost(word, field)
    if score < 0
      total = -1
    elsif total >= 0
      total += score
    end
  end
  total
end

# A blank query asks for short search tags from the title and saved brief.
# Prefer terms repeated across the goal, the handoff and canvas titles.
def topics(field)
  words = field.split(" ")
  tags = "".split(" ")
  [true, false].each do |repeated|
    words.each do |word|
      if tags.length < 4 && !tags.include?(word) && (words.count { |candidate| candidate == word } > 1) == repeated
        tags << word
      end
    end
  end
  tags.join(" ")
end

def match_lines
  STDIN.each_line.with_index(1) do |line, number|
    parts = line.chomp.split("\t", -1)
    if parts.fetch(0).empty?
      puts topics(parts.fetch(1))
    else
      puts cost(parts.fetch(0), parts.fetch(1))
    end
  end
  0
end

match_lines
