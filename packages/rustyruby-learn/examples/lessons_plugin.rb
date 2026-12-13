# Trusted native surfaces for the two interop lessons.
# The custom VaultMath function is local; itoa hosts the adapter's Cargo crate.
native_surface "itoa::VaultMath", version: "=1.0.18" do
  rust_items <<~RUST
    fn r2r_vault_double(entry: i64) -> i64 {
        entry * 2
    }
  RUST

  operation :double, on: :class, args: [:int], returns: :int do |_receiver, args|
    "r2r_vault_double(#{args.first})"
  end
end

native_surface "itoa::Buffer", version: "=1.0.18" do
  operation :new, on: :class, args: [], returns: :buffer do
    "itoa::Buffer::new()"
  end

  operation :format, on: :buffer, args: [:int], returns: :string do |receiver, args|
    "(#{receiver}).format(#{args.first}).to_owned()"
  end
end
