native_surface "score_rules::Rules", crate_path: File.expand_path("rust/score_rules", __dir__) do
  operation :adjusted_score, on: :class, args: [:int], returns: :int do |_receiver, values|
    "score_rules::adjusted_score(#{values.first})"
  end
end
