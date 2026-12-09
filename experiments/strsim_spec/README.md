# One behavioral contract, three implementations

**Question:** Can one contract compare upstream `strsim` Rust with a compiled
Ruby port? **Status:** Bounded case study. **Reproduce:** Run the four commands
below from the repository root. **Limits:** The study covers one public
function and eight selected upstream cases, not the full library.

This experiment reorganizes all eight `strsim` 0.11.1 unit tests for the public
string `levenshtein` function into a shared Minitest::Spec contract. It also
implements that one function in Ruby and compiles it with ruby2rust. It does not
port the whole strsim library or its generic sequence API.

From the repository root, with Ruby 3.4+, rustc, and Cargo:

```sh
# Real upstream Rust implementation, called through a small typed adapter:
bin/ruby2rust test --plugin experiments/strsim_spec/binding.rb \
  --format documentation experiments/strsim_spec/rust_spec.rb

# Ruby implementation, compiled to a native executable:
bin/ruby2rust test --format documentation experiments/strsim_spec/ruby_spec.rb

# The same contract and Ruby implementation, under CRuby/Minitest:
ruby experiments/strsim_spec/ruby_spec.rb

# Contract checks, differential inputs, and deliberate-bug check:
ruby experiments/strsim_spec/verify.rb
```

Both native runs print:

```text
Levenshtein distance
  when no edits are needed
    returns zero for two empty strings
    returns zero for identical text
  when one side is empty
    counts every required insertion
    counts every required deletion
  when text needs several edits
    finds the minimum edits from kitten to sitting
    includes spaces and punctuation in the comparison
    handles a longer pair of sentences
  when characters occupy multiple UTF-8 bytes
    counts characters rather than bytes in either direction

8 examples, 0 failures
```

The spec bodies live only in [contract.rb](contract.rb). Entry files select
[the upstream Rust adapter](rust_distance.rb) or [the Ruby implementation](ruby_distance.rb).
Neither backend generates the expected assertion values. The port changes the
implementation strategy but preserves the selected API's observed behavior.

The native binding pins the released `strsim = 0.11.1` crate and converts its
`usize` result to the subset's checked `i64`. Its two string arguments are supplied
by the specs; the adapter contains no edit-distance algorithm. Native Rust specs
do not require the reference Git checkout.

The executable verifier compares all ordered pairs of strings of lengths zero
through three over `a`, `b`, and `é`, plus four emoji/combining-character pairs:
1,604 comparisons against each implementation. CRuby uses explicit UTF-8 for
command-line inputs so a C locale does not change the domain to byte strings.
It also mutates a temporary copy of the Ruby substitution cost and requires the
shared contract to fail. This is bounded evidence, not an exhaustive proof.

The [study report](../../experiments/strsim_spec/STUDY.md) records selection, case mapping,
the honest source-size comparison, and two compiler gaps encountered. The initial
experiment used source workarounds; subsequent compiler fixes now support `+=`
and the direct final lookup. The current Ruby port no longer needs those workarounds.

## Attribution

Original test inputs and expectations are adapted from
[strsim v0.11.1](https://github.com/rapidfuzz/strsim-rs/tree/v0.11.1), commit
`f72cd1cbbfc0b43db217a9c57c543b025bdba863`. The original cases are preserved in
[upstream-tests.rs](upstream-tests.rs) for comparison. The upstream MIT copyright
notice and license are included in [LICENSE-strsim](LICENSE-strsim).
