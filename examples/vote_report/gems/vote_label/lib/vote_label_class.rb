class VoteLabel
  def format(name, count)
    "#{name}: #{DecimalBuffer.new.format(count)}"
  end
end
