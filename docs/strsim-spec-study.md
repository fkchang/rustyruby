# Candidate study: behavioral specs for strsim

December 8, 2026. Selected [strsim](https://github.com/rapidfuzz/strsim-rs), starting
with its public string Levenshtein-distance API. The experiment is implemented
under [examples/strsim_spec](../examples/strsim_spec/README.md).

## Why this candidate

We inspected strsim, heck, and itoa source/tests, and checked registry metadata
for those crates and semver. The [metadata snapshot](../examples/strsim_spec/crate-stats.json)
records crates.io's counters and URLs. strsim had over a billion accumulated
downloads at observation; download counts include transitive and CI fetches,
not unique users. All four candidates have substantial registry usage.

| Candidate | Fit for this experiment |
| --- | --- |
| strsim | Dependency-free string algorithms, simple public inputs/results, and a small complete API slice with semantic edge cases. Best first choice. |
| heck | Good second candidate for word boundaries and Unicode casing; its existing macro-generated test tables are already concise, and Unicode semantics make a port less trivial than its size suggests. |
| itoa | Very small public surface and compact macro-based tests; most interesting cases involve integer-width boundaries, including 128-bit types outside our current ordinary-integer subset. Less useful as the first behavioral-domain example. |
| semver | Already has an adapter in ruby2rust and rich behavior worth describing. Deferred: parsing and requirement matching make a broader first contract than the chosen single algorithm. |

Selected release: **strsim 0.11.1**, tag commit
`f72cd1cbbfc0b43db217a9c57c543b025bdba863`. The source was initially inspected at
main `dacc84c0dc61eff0ee0ff66962bcf2e17018ad26`, then checked out at the release tag
for extraction and execution. The typed binding pins the registry release.

This tests the hypothesis that descriptions encourage useful behavioral grouping.
It does not establish that native Rust tests cannot be organized: Rust modules,
descriptive function names, and macros can do that too. The original tests are
already clear; the proposed improvement is their presentation as a grouped
contract, not correcting an inherently bad suite.

## Complete coverage of the selected upstream unit-test slice

The contract preserves all eight selected functions' inputs and nine assertions.
It changes ordering and descriptions, not expected values.

| Upstream function | Behavioral grouping / example |
| --- | --- |
| `levenshtein_empty` | No edits needed: two empty strings have distance zero. |
| `levenshtein_same` | No edits needed: identical text has distance zero. |
| `levenshtein_first_empty` | Empty side: count required insertions. |
| `levenshtein_second_empty` | Empty side: count required deletions. |
| `levenshtein_diff_short` | Several edits: minimum edits from kitten to sitting. |
| `levenshtein_diff_with_space` | Several edits: spaces and punctuation participate. |
| `levenshtein_diff_longer` | Several edits: the original pair of longer sentences. |
| `levenshtein_diff_multibyte` | Unicode: character count rather than byte count, both directions. |

The public integration test `levenshtein_works` repeats the kitten/sitting case;
its input/expectation is represented. Other algorithms, normalized distances,
generic non-string inputs, and the rest of upstream's suite are not claimed as
ported. The extracted [Rust tests](../examples/strsim_spec/upstream-tests.rs) and
new [shared contract](../examples/strsim_spec/contract.rb) are both available for
review. The upstream MIT notice is retained beside them.

## Execution evidence

Ran upstream at the pinned tag:

```sh
cargo test --manifest-path reference/strsim/Cargo.toml --lib tests::levenshtein_
```

Result: eight passed, zero failed; 80 other unit tests filtered out. This is not
a claim that the full upstream test suite was run.

Ran the exact same `contract.rb` through:

1. `strsim::levenshtein` using a typed native binding.
2. The Ruby implementation compiled by ruby2rust.
3. The Ruby implementation under CRuby and real Minitest.

All eight examples / nine assertions passed. The two native documentation reports
were identical. The [verifier](../spec/verify_strsim_study.rb) also compared 1,604
input pairs across all three implementations, then changed substitution cost in
a temporary Ruby copy and confirmed the contract failed.

The first differential run exposed an environmental mismatch: under `LC_ALL=C`,
CRuby's command-line `é` arrived as a binary string and counted as two bytes,
where Rust's string counted one character. Running that reference driver with
`-EUTF-8` aligns the input domain. This is a documented domain requirement, not
an algorithm discrepancy being ignored. The port's contract is UTF-8 character
distance, not arbitrary Ruby encodings or grapheme-cluster distance. The extra
combining-character comparisons do not imply Unicode normalization.

## Concision: a mixed result

Counts exclude blank/comment-only lines. The upstream test slice also excludes
the standalone comparison file's added `use` line. Bytes are UTF-8 bytes of those
retained lines, with a newline after each. The [recorded counts](../examples/strsim_spec/source-counts.json)
make the scope explicit; these are not tokenizer measurements.

| Source | Nonblank code lines | UTF-8 bytes |
| --- | ---: | ---: |
| Original eight Rust tests | 35 | 899 |
| Shared Minitest::Spec contract | 25 | 1,217 |
| Native binding | 5 | 282 |
| Rust-facing Ruby call adapter | 4 | 120 |
| Native entry file | 3 | 88 |
| Full native-spec authoring surface above | 37 | 1,707 |

The DSL contract uses one-line examples for simple cases; Rust uses conventional
multiline test functions. Fewer lines therefore partly reflects formatting.
The prose adds bytes, and including adapters removes the line-count advantage.
This experiment does **not** establish a token-efficiency win.

What it does demonstrate is a reusable behavioral hierarchy and one contract
driving two implementation languages. Whether that is higher signal-to-noise for
a reader is a judgment to make from the side-by-side sources and generated
documentation, not from a favorable count alone. Larger suites may amortize the
binding, while table-driven Rust could compress the baseline further.

## Ruby port and useful support gaps

**Follow-up:** both gaps below are now fixed. The current example uses `+=` and
returns `row.fetch(b.length)` directly. The compiler materializes owned values
at helper/conditional tails so temporary borrow guards end before their owners
drop. `spec/verify_assignment_returns.rb` covers the fixes, and the shared
eight-case contract plus all 1,604 differential pairs still pass. The account
below preserves what the initial experiment revealed.

The Ruby implementation computes a row of edit distances at a time, using
character arrays, loops, comparisons, array append, `fetch`, and local assignment.
It passed without compiler changes, after two source-level workarounds:

1. **Compound local assignment in this helper:** `j += 1` was rejected as an
   unsupported `local_variable_operator_write_node`. `j = j + 1` worked. This is
   a concrete missing convenience for ordinary algorithms; do not generalize it
   into a claim that no compiler path supports `+=`.
2. **Final lookup from a shared local array:** returning `row.fetch(b.length)`
   directly generated Rust E0597 because a temporary RefCell borrow outlived the
   local at the block tail. `result = row.fetch(b.length); result` worked. The
   compiler should eventually emit the appropriate temporary itself.

These became concrete supported-subset fixes rather than new surface-language
ownership syntax. The regression covers scalar, string, and conditional returns,
numeric compound-assignment evaluation order, type rejection, and overflow.

The port is not a performance replacement for strsim yet. It constructs character
strings and a fresh row per outer iteration; upstream reuses a cache and iterates
characters. The compiler also uses shared storage for the local row alias. No
runtime, allocation, or scaling benchmark was run. Matching outputs does not
establish equivalent allocation behavior or support for every generic sequence.

## Suggested continuation

The candidate is validated for this first experiment. Keep the eight-case suite
as a shared contract and use it to judge API/readability changes. If the grouping
is useful, extend to another integer-distance API or compare heck's word-boundary
tests next. Do not port all of strsim before deciding whether the spec-authoring
experience is worth expanding. The independent SeaORM work need not wait on it.
