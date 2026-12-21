# Can a Ruby contract catch a shared rounding bug?

A discount is the amount saved, in whole cents. Round to the nearest cent
and give the customer the extra cent on ties. At 50% off one cent, either
zero or one passes a range check. Only one satisfies that policy.

The [ordinary method](discount.rb) has no annotations. Its [separate
contract](policy.rb) is executable Ruby. The key clause reads

```ruby
ensures "nearest cent, half up" do |cents, percent, result|
  error = result * 100 - cents * percent
  error > -50 && error <= 50
end
```

In hundredths of a cent, rounding down by exactly 50 is forbidden and
rounding up by exactly 50 is allowed. This avoids copying the method's
add-and-divide algorithm. Hand-calculated cases in [the tests](test_contract.rb)
exercise the policy itself. Deciding that this is the right business rule
still belongs to the reader. Rounding the final price can give a different answer.

## Reproduce

From this directory with the checkout's Ruby 3.4+ and Rust toolchain, run

```sh
../../bin/rustyrb doctor
ruby test_contract.rb --seed 42
ruby check.rb discount.rb
ruby check.rb truncating.rb   # intentional failure, exit 1
```

Observed locally on arm64 macOS at compiler revision 0c4270d with Ruby
3.4.10, rustyruby 0.0.1 and rustc 1.92.0. Doctor passed. Minitest reported
6 tests and 45 assertions passing. No release files or dependencies change.

| Method | Exit | Different results | CRuby violations | RustyRuby violations |
|---|---:|---:|---:|---:|
| discount.rb | 0 | 0 | 0 | 0 |
| truncating.rb | 1 | 0 | 61 | 61 |

First failing case from the second command that runs the checker

```text
CRuby truncating.rb:1 discount(cents=1, percent=50) result=0
  policy.rb:6 ensures nearest cent, half up
RustyRuby truncating.rb:1 discount(cents=1, percent=50) result=0
  policy.rb:6 ensures nearest cent, half up
```

[Check.samples](check.rb) crosses ten prices with nine rates including
both domain endpoints, just outside each bound, and 49/50/51 percent.
It adds 100 seeded pairs (42). Of 190 candidates, 34 fail a requirement
and never reach either method. Both programs run the same 156 remaining
calls in order. Counts are failing inputs per runtime, even if multiple
clauses fail. The checker prints the first witness per category.

## What the checker trusts

* Use trusted, definition-only source files and trusted policies. CRuby
  evaluates the source in an anonymous module to read the method signature
  and executes the DSL. There is no sandbox. One top-level method with
  required positional integers is the target. Block names and order must
  match its parameters, with a final reserved `result` for guarantees.
  Clauses use Ruby truthiness and should be pure. Requirements filter
  generated calls. They do not guard callers in production.
* The harness appends literal calls to a temporary copy and runs CRuby and
  `bin/rustyrb run` separately. Both must exit successfully and emit one
  decimal integer per call. Execution or decoding errors abort the check.
  Parity compares decoded values only. This assumes integer returns and
  no other output. It cannot distinguish a numeric string from an integer.
  It ignores successful stderr, object identity, timing and side effects.
* CRuby evaluates the same predicates on each output independently. Trust
  includes those predicates, argument generation and binding, serialization,
  the runner and the execution environment. The largest numerator here is
  100,000,050, safely within signed 64-bit arithmetic. These samples say
  nothing about overflow elsewhere, invalid calls or unsampled inputs.
  Agreement provides evidence about these translations. It cannot establish
  the policy or prove compiler correctness.

## Optional Kani proof

[Rattle's overview and Vec example](https://github.com/anthropics/rattle/blob/3237c1496bb7566637d2bacf51c67d8c984d4e56/README.md#overview)
put caller obligations and result guarantees beside a function. Reuse that
split, explicit result binding and the idea of naming state at a point in
time. Rattle is a separate Rust-like research language. AnTT expresses
contracts and proofs over Rattle's MIR, with the source frontend trusted.
Its verified backends do not cover RustyRuby's ordinary Rust output. Using
that stack would require another translation and a justification of how
it preserves Ruby semantics. No Rattle code or toolchain is used here.

[proof.rb](proof.rb) generates two [Kani](https://model-checking.github.io/kani/)
harnesses from the same policy. Run from this directory with Ruby 3.4+
and Kani 0.68.0. For a checkout-local installation with rustup, follow
the [installation guide](https://model-checking.github.io/kani/install-guide.html)
using a private prefix. Skip installation if the local tool is already set up.

```sh
export KANI_HOME="$(cd ../.. && pwd)/target/contracts-kani"
cargo install --locked --root "$KANI_HOME" kani-verifier --version 0.68.0
RUSTUP_HOME="$KANI_HOME/rustup" "$KANI_HOME/bin/kani" setup
```

For that installation, run the following in a subshell. With an existing
system Kani on PATH, omit the two exports.

```sh
(
  export RUSTUP_HOME="$KANI_HOME/rustup" PATH="$KANI_HOME/bin:$PATH"
  ruby test_proof.rb --seed 42
)
```

To inspect either generated unit with the same environment, run

```sh
out=$(mktemp -d)
ruby proof.rb discount.rb > "$out/discount.rs"
ruby proof.rb truncating.rb > "$out/truncating.rs"
kani "$out/discount.rs" --solver kissat
kani "$out/truncating.rs" --solver kissat -Z concrete-playback --concrete-playback print
```

The last command should exit 1. Look for the assertion witness in
`verify_discount`. The separate `tie_reachable` harness also prints a
coverage witness, which only shows the assumptions admit (1, 50).

### What was proved

The generator appends a literal call to force method emission, then
appends the harnesses to the **unchanged stdout** of `bin/rustyrb emit`.
The proof calls `rule_discount` with two symbolic i64s. It includes the
emitted checked arithmetic and `r2r_integer_division`. The example main
and its printing code are outside the proof.

Prism translates each requirement into an assumption and each guarantee
into an assertion labeled with the policy line. The current translator
targets only `discount(cents, percent)`, integer literals and locals,
fresh local assignments, inclusive `between?`, comparisons, addition,
subtraction, multiplication and conjunction. It rejects other expressions.
Predicates use i128 with overflow checks. The implementation remains i64.
The DSL still executes as trusted Ruby for binding checks.

On arm64 macOS with Kani 0.68.0, Kissat and nightly-2026-08-21, the
loop-free correct implementation satisfied both assertions for all
**101,000,101** integer pairs in the declared domain. Kani reported
0 of 21 checks failed. One check was unreachable in the division helper's
negative rounding adjustment. Both policy checks were reachable and the
tie cover succeeded for both programs.

The truncating version failed 1 of 19 checks at `policy.rb:6`. Its range
guarantee passed. Kani's assertion playback gave 912,241 cents at 94%,
exactly 857,506.54 cents. [test_proof.rb](test_proof.rb) decodes the
little-endian i64 playback bytes from Kani's printed Rust test and replays
the pair through the existing checker. CRuby and compiled RustyRuby both
returned 857,506 for truncation and passed the correct version (857,507).
The proof suite passed 4 tests and 25 assertions. Witnesses can vary.
The decoder and diagnostic checks depend on Kani's output format.

The result trusts the policy translation, the selected emitted function,
Kani's Rust model, CBMC and the SAT solver. It does not establish that the
policy matches business intent, that Ruby lowering preserves semantics,
or that the native executable implements the verified Rust. The earlier
differential tests remain separate evidence for those sampled calls.

For mutable inputs, first test passing one array twice versus two equal
arrays. Preserve the alias relationship when constructing each call, take
a pre-call snapshot, then compare returned values, both post-call views
and identity observations. Specify allowed writes explicitly. Independent
copies of each argument could hide an observable aliasing bug.
