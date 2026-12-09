rust_import "strsim::Distance", as: :RustDistance

def distance(left, right)
  RustDistance.levenshtein(left, right)
end
