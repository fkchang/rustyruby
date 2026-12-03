module ProjectSwitching
  def self.classify(count)
    case count
    when 0..3 then 'low'
    when 4..8 then 'moderate'
    else 'high (GEA style)'
    end
  end
end
