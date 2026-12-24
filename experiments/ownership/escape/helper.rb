# frozen_string_literal: true

def prefix?(value)
  value.start_with?("order:")
end

def accepted?(line)
  prefix?(line)
end

def count_matches(payload, repetitions)
  matches = 0
  repetitions.times do
    snapshot = payload
    matches += 1 if accepted?(snapshot)
  end
  matches
end

puts count_matches(STDIN.gets.to_s, 100000)
