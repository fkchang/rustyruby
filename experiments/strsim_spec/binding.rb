native_surface "strsim::Distance", version: "=0.11.1" do
  operation :levenshtein, on: :class, args: [:string, :string], returns: :int do |_receiver, values|
    "i64::try_from(strsim::levenshtein(&(#{values[0]}), &(#{values[1]}))).expect(\"distance outside i64 range\")"
  end
end
