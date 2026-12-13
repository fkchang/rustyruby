rust_import "itoa::Buffer", as: :DecimalBuffer

# itoa is a published Rust crate; its Buffer formats an integer without Ruby IO.
buffer = DecimalBuffer.new
puts "Vault number: #{buffer.format(42)}"
