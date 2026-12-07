native_surface "itoa::Buffer", version: "=1.0.18" do
  operation :new, on: :class, args: [], returns: :buffer do
    "itoa::Buffer::new()"
  end
  operation :format, on: :buffer, args: [:int], returns: :string do |receiver, args|
    "(#{receiver}).format(#{args.first}).to_owned()"
  end
end
