contract :discount do
  requires("supported price in cents") { |cents, percent| cents.between?(0, 1_000_000) }
  requires("valid percentage") { |cents, percent| percent.between?(0, 100) }

  ensures("savings stay within the price") { |cents, percent, result| result.between?(0, cents) }
  ensures "nearest cent, half up" do |cents, percent, result|
    error = result * 100 - cents * percent
    error > -50 && error <= 50
  end
end
