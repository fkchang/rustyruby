# Feature requests

## Project-local and gem-provided conversions

The first implementation supports opt-in expression and iteration conversions for zero-argument receiver calls. The score report exercises integer-array `sum` and array `each_with_index`. See the [usage and examples](README.md#opt-in-conversions). Future candidates include conversions with positional arguments and `find_index` with an optional result.

## Ruby wrappers for native libraries

The StreamWeaver-style screen plugin expands Ruby declarations into the existing Ratatui binding. Its implementation repeatedly checks block shape, literal keywords and allowed values against the Prism tree. A candidate for the next wrapper is a shared Ruby API for declaring those rules. Measure both the application source and the code a binding author has to maintain. The upstream Charm counter is a separate test of persistent state, key handlers and redraw.

## Explicit boundary types — planned

Infer types from Ruby expressions and callers. When there is insufficient evidence, accept a standard RBS sidecar signature for the method. The first target is an exported library method with no Ruby caller. Check its implementation and any known calls against the declared parameter and return types. Report conflicts at the Ruby source and identify the signature. For example:

```rbs
module ThresholdSearch
  def self.first_at_least: (Array[Integer], Integer) -> Integer?
end
```

In this subset `Integer` maps to checked `i64`, and a nullable result maps to Rust `Option`. Let the compiler choose borrowing for read-only arguments. Keep inline RBS comments as a later ergonomics option. Native crate bindings now validate their Ruby API from an RBS sidecar. RBS for Ruby-defined exports remains planned. The working library export interface today is positional `--param` flags.

## Language escape hatch — deferred

Keep Ruby backticks reserved for shell command substitution. Shell execution itself is a future capability. Provide a separate, explicit form for embedded code. The request mentions arbitrary Ruby; the Opal analogy also suggests embedding target-language Rust. Decide which execution model is wanted before choosing syntax. Embedded Rust needs a typed interface for inputs, return value and ownership. Arbitrary Ruby at runtime requires an interpreter or a Ruby process. Compile-time Ruby is a third option for generating static declarations.
