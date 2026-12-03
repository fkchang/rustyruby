module ThresholdSearch
  def self.first_at_least(values, minimum)
    values.find { |value| value >= minimum }
  end
end
