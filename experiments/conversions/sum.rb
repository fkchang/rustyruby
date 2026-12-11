expression(:checked_total, receiver: [:vec, :int], returns: :int) do |values|
  "(#{values}).iter().copied().try_fold(0_i64, i64::checked_add).expect(\"integer outside i64 range\")"
end
