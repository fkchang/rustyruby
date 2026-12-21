# Does the second argument see a write to the first?

[replace.rb](replace.rb) replaces the first element of `left`, then yields
the first element of `right`. Our caller returns that observation unchanged.
[stale.rb](stale.rb) caches the observation before writing. With separate
arrays, even two arrays containing the same number, both implementations
satisfy the [contract](policy.rb). With one array passed twice, the cached
value can be wrong even when both arrays end in exactly the expected state.

```ruby
ensures "only a shared array sees the write" do |before, after, value, result|
  after.right == (before.shared? ? after.left : before.right)
end

ensures "report the current value" do |before, after, value, result|
  result == after.right.first
end
```

The other clause requires `after.left == [value]`. The before and after
objects in [the CRuby checker](state_contract.rb) contain frozen snapshots.
Each snapshot tests `equal?` on the original arrays and copies shared
storage once. Comparing contents with `==` would misclassify separate,
equal inputs. Shallow copies suffice for integer elements.

## Reproduce

Use Ruby 3.4+ and [the optional Kani installation](../README.md#optional-kani-proof).
From this directory with the checkout-local installation, run

```sh
export KANI_HOME="$(cd ../../.. && pwd)/target/contracts-kani"
export RUSTUP_HOME="$KANI_HOME/rustup" PATH="$KANI_HOME/bin:$PATH"
ruby test_arrays.rb --seed 42
```

For an existing Kani on PATH, omit the exports. To inspect generated code
and get the raw counterexample, run

```sh
out=$(mktemp -d)
ruby generate.rb replace.rb > "$out/replace.rs"
ruby generate.rb stale.rb > "$out/stale.rs"
kani "$out/replace.rs"
kani "$out/stale.rs" -Z concrete-playback --concrete-playback print
```

The final command should exit 1. On arm64 macOS with Kani 0.68.0 and CBMC
6.11.0, the observed failed checks were

| Ruby method | Shared | Distinct |
|---|---:|---:|
| Write then read | 0 / 632 | 0 / 640 |
| Read then write | 1 / 632 | 0 / 640 |

All three guarantees were reachable in each harness. Nine checks per harness
were unreachable, including vector growth and index arithmetic. Kani warned
about caller location and foreign functions in the compilation unit. No
reachable unsupported operation or unwinding failure was reported.

Kani's shared witness for the stale method had seed 0 and replacement
−9,223,372,036,854,775,808. Both views contained the replacement but the
result was 0. Only the last clause failed at `policy.rb:10`. The test
decodes Kani's little-endian playback values, runs the Ruby predicates
and checks the compiled program's two lengths, two elements and result
against CRuby. With two separate [0] arrays, the right array stayed [0]
and returning 0 was correct.

## Proof boundary

The compiler rejects an ordinary non-block helper that writes through a
borrowed array parameter. This experiment uses a method with `yield` and
an identity block. That specialization takes `Rc<RefCell<Vec<i64>>>`
handles. [calls.rb](calls.rb) builds the arrays, passes both handles,
and collects caller-visible state. The emitted shared caller clones an Rc
handle. The distinct caller creates a second allocation. Both callers and
both specialized method bodies come directly from `rustyrb emit`.
[generate.rb](generate.rb) appends a TryFrom import for standalone Kani
and two harnesses. It does not patch the emitted operations.

Each harness uses arbitrary i64 seeds and replacement values. The distinct
seeds are independent and can be equal. The before state comes from those
inputs and the known sharing arrangement in the Ruby caller. After state
uses (length, first element) pairs, with separate assertions that the
observations have the expected shape and both arrays remain singletons.
The generator translates this policy's Prism expressions, including the
conditional, singleton literals, equality and first-element access.
Unrecognized expressions stop generation.

The proof covers these two callers, singleton integer arrays, the identity
block and the three observable guarantees under Kani's model with unwind
bound 5. It trusts the observation code, the mapping from policy to Rust
and the verifier. It does not establish pointer identity independently,
exclude temporary writes that were undone, or cover arbitrary array lengths,
nested references, other blocks, general compiler parity or native binaries.
