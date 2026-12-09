def qualifies?(value)
  value >= 80
end

def classify(value)
  if value >= 90
    "distinction"
  elsif qualifies?(value)
    "qualified"
  else
    "below threshold"
  end
end
