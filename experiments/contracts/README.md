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

## Optional verification direction

[Rattle's overview and Vec example](https://github.com/anthropics/rattle/blob/3237c1496bb7566637d2bacf51c67d8c984d4e56/README.md#overview)
put caller obligations and result guarantees beside a function. Reuse that
split, explicit result binding and the idea of naming state at a point in
time. Rattle is a separate Rust-like research language. AnTT expresses
contracts and proofs over Rattle's MIR, with the source frontend trusted.
Its verified backends do not cover RustyRuby's ordinary Rust output. Using
that stack would require another translation and a justification of how
it preserves Ruby semantics. No Rattle code or toolchain is used here.

For this finite integer example, try [Kani](https://model-checking.github.io/kani/)
first. It analyzes Rust and can check assertions, panics and overflow.
Inspecting `bin/rustyrb emit` with a literal call showed `rule_discount`
using checked multiplication and addition and `r2r_integer_division`.
Append a proof harness to that same emitted unit so the real helper is
included. Choose symbolic i64 arguments, assume the two bounds, call the
emitted function and assert the range and error interval using widened
i128 arithmetic. Check reachability of the tie and require the truncating
variant to produce a witness. Reject unsupported predicates during lowering.
A successful check would still depend on faithful policy translation,
the verifier's model and applicable bounds. Ruby-to-Rust lowering and the
final executable would remain outside it. No verifier was run here.

For mutable inputs, first test passing one array twice versus two equal
arrays. Preserve the alias relationship when constructing each call, take
a pre-call snapshot, then compare returned values, both post-call views
and identity observations. Specify allowed writes explicitly. Independent
copies of each argument could hide an observable aliasing bug.
