require "parallel"

# Workers may finish in any order; map returns plans in input order.
doors = ["west", "north", "east"]
plans = Parallel.map(doors, in_threads: 2) { |door| "check #{door}" }
puts plans.join(", ")
