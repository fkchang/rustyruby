# What does knowing the types buy us?

On these five methods, the compiler already knows every type we would give it.
The biggest opportunities are in what it does with a value after inference.
The initial spike used handwritten prototypes.

[Read the full investigation and commit history](../../docs/engineering/ruby-to-rust-performance.md), including the application benchmarks that followed this study.

The [next spike](escape/README.md) asks how much more we can save by
following uses across helpers. It compares the shipping compiler, local
analysis and cross-method analysis on the same Red Leader matcher.

## Compiler follow-up

[Optimized samples](optimized.csv) use the compiler changes in this checkout.
The original measurements below are the baseline. Medians in ns per call
compare the original repeat run with a fresh run of the same harness.

| Work | Before | After | Handwritten in new run |
| --- | ---: | ---: | ---: |
| Prefix | 17.38 | 1.27 | 1.30 |
| 16-byte lookup | 29.74 | 9.04 | 7.85 |
| 4 KiB lookup | 92.94 | 8.99 | 7.80 |
| Histogram | 19,119 | 7,552 | 7,543 |

The compiler now borrows literal patterns, checks string emptiness inside
the hash, and uses a local HashMap for the nonescaping integer histogram.
For a repeated local key and literal fallback and increment it also combines
the two probes with the entry API, retaining checked addition. This goes
further than the ordered intermediate prototype. The annotated and unannotated
kernels still emit identical Rust. The [contracts lesson](../../docs/tutorials/contracts.md)
demonstrates where declarations add information. Cross-run timing is noisy.

## Reproduce

From the checkout with Ruby 3.4+, the rbs gem, rustfmt and rustc available, run

```sh
ruby experiments/ownership/run.rb > /tmp/ownership.csv
ruby experiments/ownership/summary.rb /tmp/ownership.csv
```

[Inputs](kernels.rb) include calls so inference has evidence. The [runner](run.rb)
emits twice from the same path with line numbers preserved. Removing the RBS
comments produced byte-identical Rust. The runner also parses the five signatures
and generates Rust function pointer checks against the emitted methods, using
the compiler's existing borrowing conventions. These checks are specific to the
fixtures. RBS itself says nothing about the lifetime of a String.

The runner checks compiled stdout against CRuby, then replaces the entry point
with the [timing harness](bench.rs). It checks results before timing, including
missing and empty strings and histogram boundary cases. Each variant runs in the
same optimized executable with black-boxed inputs and outputs, a warmup and
12 measured rounds in rotating order. Input construction and printing are
excluded. The histogram creates its own table on each call.

## Observations

Compiler revision `35f6f21`, macOS arm64, Ruby 3.4.10, RBS 4.2.0, rustc 1.92.0,
edition 2021, `-O`. Median ns per call from [the repeat run](repeat.csv).
[First run](samples.csv) used the same harness before adding function pointer checks.

| Work | Generated | Ownership change | Handwritten Rust | Gap closed |
| --- | ---: | ---: | ---: | ---: |
| Checked integer addition | 0.84 | — | 1.14 | — |
| Checked sum of 1,024 integers | 295.49 | — | 305.35 | — |
| String prefix | 17.38 | — | 1.11 | — |
| Fetch and test 16-byte string | 29.74 | 8.88 | 7.85 | 95% |
| Fetch and test 4 KiB string | 92.94 | 8.80 | 7.65 | 99% |
| Count 1,024 items in 16 buckets | 19,119 | 11,095 | 8,850 | 78% |

Gap closed is (generated − intermediate) / (generated − handwritten).
For example, borrowing the 4 KiB value saves 91% of generated time and
closes 99% of the gap. These are hand-written estimates of attainable
changes, not speedups delivered by the compiler. Small differences near a
nanosecond are sensitive to harness overhead. Hash seeds, scheduling and code
layout vary. Do not extrapolate a whole-program speedup.

* **Types.** No extra type information here. Addition uses i64, sum already
  borrows a slice, and both preserve overflow checks. There is no evidence
  of a numeric penalty in this test. We did not test ambiguous inputs,
  polymorphic specialization or a compiler that consumes inline RBS.
* **Prefix.** The argument is already &str. The emitter creates an owned
  prefix with `"log".to_owned()`. Handwritten Rust passes the literal
  directly. This is a local emission change with no need for escape analysis.
* **Lookup.** The generated method clones a hash handle and its fetched String.
  The intermediate borrows the entry under the same RefCell guard only for
  the empty check. The final version uses HashMap. Only hits are timed.
  Preserve fallback evaluation and release the guard before callbacks or
  mutation. A returned or stored value requires separate lifetime reasoning.
* **Histogram.** The intermediate keeps the ordered entries, index, modulo,
  checked addition and fetch/set probes. It accesses local data directly
  without Rc, RefCell or handle clones. This estimates their combined effect
  including optimizer changes. Handwritten Rust also drops ordering and uses
  the entry API. The method exposes only a count. An escaping table, aliases
  observing writes or observable iteration order would need separate proofs.

## Original experiment plan

1. Borrow literal prefixes and test empty and Unicode prefixes.
2. Fuse immediate read-only uses of fetched strings. Verify hits, misses,
   side-effecting defaults and alias mutation before widening the optimization.
3. Prove a scratch table stays local across assignments, calls, fields, returns
   and captured blocks. Keep shared storage when uncertain. Measure again.
4. In parallel, use [inline RBS contracts](../../docs/application-guide.md#design-types-and-ownership)
   to seed inference where evidence is missing. Test a method without callers,
   an empty collection and a contradictory call. Measure newly accepted programs
   separately from improvements on already compilable code.
