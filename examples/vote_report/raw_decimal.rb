require "vote_label/itoa"
rust_import "itoa::Buffer", as: :DecimalBuffer

puts DecimalBuffer.new.format(-42)
