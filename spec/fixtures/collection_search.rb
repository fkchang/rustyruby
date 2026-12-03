module CollectionSearch
  def self.first_positive(values)
    values.find { |value| value > 0 }
  end
end
