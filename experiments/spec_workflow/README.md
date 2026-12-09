# Minitest::Spec for Ruby and Rust code

**Question:** Can a small spec DSL test compiled Ruby code and an independent
Rust crate? **Status:** Compiler feature proof with an isolated verifier.
**Reproduce:** Use the Ruby/native commands and `ruby experiments/spec_workflow/verify.rb`
below. **Limits:** The supported subset and execution contract are listed below.

The official name is **Minitest::Spec**, or Minitest's spec DSL. ruby2rust now
compiles a small subset of that DSL into ordinary Rust `#[test]` functions.
Nested descriptions are retained as metadata for documentation-style reporting.
The native executable does not embed Ruby, Minitest, or RSpec. This is the
recommended test-authoring style, and documentation output is the default.

## Test Ruby application code

From the repository root, with Ruby 3.4+ and rustc available:

```sh
ruby experiments/spec_workflow/test/rules_spec.rb
bin/ruby2rust test experiments/spec_workflow/test
```

Both runs execute three examples against the same Ruby-defined rules. The first
uses real Minitest on CRuby; the second uses the compiled native implementation.

```text
Score rules
  #adjusted_score
    adds the bonus before doubling
    includes the bonus for a zero score
    does not discard the bonus

3 examples, 0 failures
```

The spec source combines ordinary assertions and spec expectations:

```ruby
describe "Score rules" do
  describe "#adjusted_score" do
    it "includes the bonus for a zero score" do
      _(adjusted_score(0)).must_equal 6
    end
  end
end
```

Select by a literal substring of the full description:

```sh
bin/ruby2rust test --name "zero score" experiments/spec_workflow/test
```

`--name` uses documentation mode. A filter that matches nothing fails rather
than presenting an empty run as passing. Use `--format native` without `--name`
for Rust's usual test harness output. Both formats accept spec and class-based tests.

## Test hand-written Rust

Yes: the subject under test can be an independent Rust library, with no
ruby2rust-generated application implementation. This example's
[library](rust/score_rules/src/lib.rs) exports `adjusted_score(i64) -> i64`.
The [binding](binding.rb) describes the Ruby-facing call and selects that local
Cargo crate. The [native spec](native/score_spec.rb) calls it directly:

```ruby
rust_import "score_rules::Rules", as: :RustRules

describe "Hand-written Rust score rules" do
  it "adds the bonus before doubling" do
    _(RustRules.adjusted_score(12)).must_equal 30
  end
end
```

Run with Cargo and rustc available:

```sh
bin/ruby2rust test --plugin experiments/spec_workflow/binding.rb \
  --format documentation experiments/spec_workflow/native
```

This runs two native tests against the Rust crate. It does not call the Ruby
implementation in `rules.rb`. Changing the Rust multiplier makes these tests
fail. The compiler also rejects calls whose arguments conflict with the typed
binding, before native execution.

The binding uses the existing native-surface mechanism with a new `crate_path:`
alternative to `version:`:

```ruby
native_surface "score_rules::Rules", crate_path: File.expand_path("rust/score_rules", __dir__) do
  operation :adjusted_score, on: :class, args: [:int], returns: :int do |_receiver, values|
    "score_rules::adjusted_score(#{values.first})"
  end
end
```

`Rules` is the binding's Ruby-facing surface, not a required Rust class. The
adapter calls the public Rust free function. `crate_path` must contain a Cargo
manifest; use an absolute path resolved beside the binding. It and `version`
are mutually exclusive. The dependency key here matches the crate package name.

This is explicit binding support, not automatic Rust API discovery. Rust
functions must be accessible to the generated test crate, so private functions
need a public testing interface or Rust's own internal unit tests. Complex
generic, borrowed, async, or custom-type APIs need appropriate adapters. The
native spec is compile-only source: `rust_import` has no CRuby implementation.

## Supported subset and execution contract

- Literal string `describe` groups, nested freely, containing `describe` or `it`.
- Literal string `it` descriptions with parameterless blocks.
- Existing `assert_equal`, boolean `assert`, and boolean `refute`.
- `_(actual).must_equal expected` and `_(actual).wont_equal expected`; the actual
  expression is evaluated before the expected expression, once each.
- Ordinary supported application statements inside each example.
- Existing `Minitest::Test` classes can use the same documentation reporter.
- Directory discovery includes `*_test.rb`, `test_*.rb`, and `*_spec.rb`.

Hooks, `let`, `subject`, shared examples, mocks, dynamic descriptions, class-valued
`describe`, and assertions nested inside control-flow statements are outside this
first subset. RSpec's `expect(...).to eq(...)` is not implemented. Unsupported
group declarations are rejected at their source location.

Documentation mode executes examples serially in source/discovery order, using
one native process per example with Rust's exact-name filter. This avoids parsing
human-formatted test results or requiring unstable libtest JSON. It also has
process-launch overhead and does not share process-global state between examples.
It is not a promise of Minitest's randomized/shared-process execution semantics.
Each example's data/setup should be independent. Opt-in `--format native` uses
the normal harness, including its default parallel scheduling.

Passing-example output is suppressed in documentation mode. On failure the
reporter prints the example location and native details; compiled assertions
include their Ruby file and line. Human descriptions and unique native names
are stored separately, so duplicate descriptions do not overwrite tests.

## Verification

The spec frontend and reporter ship inside the `ruby2rust` gem, alongside the
compiler and CLI. Native test execution does not require installing Minitest;
running these specs under CRuby does require the ordinary Minitest gem. A separate
testing-support gem is not needed for this subset.

```sh
ruby experiments/spec_workflow/verify.rb
```

The verifier runs CRuby/native comparisons, native and documentation formats,
filtering, failure paths, duplicate descriptions, unsupported hooks, expectation
evaluation order, class-based reporting, local Rust linkage, typed argument
rejection, and a deliberate change to the Rust implementation. It changes only
temporary copies of these fixtures.
