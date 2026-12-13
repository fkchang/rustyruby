# Step 5: parallel scouts report in the same order as the door list.
require "parallel"

doors = ["west", "north", "east"]
plans = Parallel.map(doors, in_threads: 2) { |door| "pending" }
puts plans.join(", ")
