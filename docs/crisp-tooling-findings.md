# Crisp: executed language and tooling study

December 8, 2026. Inspected and built Crisp 1.11.1 at commit
`2f37e567d66989b9b6369f74e1c405be5808f05c` (November 6, 2026).
This is a bounded experiment, not a general quality verdict on the project.

## Conclusion for ruby2rust

Adopt the idea of making inferred decisions inspectable. Do not assume that
ownership inference, a `check` command, an LSP, or a source-map data structure
establishes a complete development environment. In this experiment, Crisp ran a
small multi-file native application successfully, but testing, diagnostics,
unsaved editor analysis, and original-source debugging had important gaps.

For our immediate goal, prioritize consistent compile/test behavior, precise
source diagnostics, and the source-debugger experiment before expanding inference
to hide increasingly complex Rust behavior.

## Reproducible fixture and environment

The [fixture](studies/crisp/crisp.toml) has two source modules, a vector of scores,
a function mutating the first element, a read-only helper, and Rust `serde_json`
calls. The final version has two runtime tests and one expected typecheck-failure
test. [Captured receipts](studies/crisp/receipts.txt) include successes and failures.

Built with local `rustc 1.92.0` and `cargo 1.92.0` on macOS arm64. Neither Crisp
nor reveal was already installed. Cloned upstream into ignored `reference/crisp`.
`cargo build --locked -p crisp-lang -p crisp-lsp` refused because the lockfile
needed updating. Building without `--locked` resolved dependencies and succeeded;
the checkout had no tracked changes afterward. The resulting dependency
resolution is local evidence, not a reproducible upstream locked release build.

To repeat the final fixture from this repository after building Crisp:

```sh
reference/crisp/target/debug/crisp check docs/studies/crisp
reference/crisp/target/debug/reveal ownership docs/studies/crisp
reference/crisp/target/debug/crisp run docs/studies/crisp
reference/crisp/target/debug/crisp test docs/studies/crisp
```

These commands create generated artifacts in the fixture directory. Our execution
used an equivalent copy under ignored `reference/crisp-study`; generated files
were not added to the repository.

## Compilation, inference, and Rust libraries

Observed successful application output:

```text
first=15 count=3
"[10,20,30]"
```

`reveal ownership` explained the helper boundaries:

```text
adjust(xs: &mut vec<float>) -> ()
build_scores() -> vec<float>
first(xs: &vec<float>) -> float
main() -> ()
```

The emitter agreed: the Rust helper accepts `&mut Vec<f64>`, the reader accepts
`&Vec<f64>`, and the caller's vector is mutable. The source author did not write
Rust references or lifetime syntax. This is a concrete example of useful inference.

`reveal errors` marked `main` as fallible with `Thrown`; generated Rust converts
the known serde_json errors into `CrispError::Thrown` and propagates them using
`?`. This demonstrates the supported serde_json bindings, not arbitrary crate
API discovery. The documented interop path for other functions requires explicit
`extern rust` signatures or sidecars with a limited supported type vocabulary.

`reveal map` returned coarse statements that locals drop at block end. It did not
give a precise allocation/copy inventory. Ownership display code can print
auto-clone and fallback notes, but our executed outputs do not establish that
every emitted clone is explained.

Recommendation: extend `ruby2rust explain` to report inferred type, borrowing,
mutation, error behavior, and generated code. Any claim about copies or allocations
should describe actual lowering decisions, not generic notes about Rust scope.

## A check/build disagreement

Changed the caller from mutating `scores` directly to:

```text
scores := build_scores()
alias := scores
adjust(alias)
log("first={first(scores)} count={len(scores)}")
```

`crisp check` succeeded and `reveal ownership` showed no warning. `crisp run`
failed with Rust E0382, borrow of moved value `scores`. Generated Rust used
`let mut alias = scores` and subsequently borrowed `scores`.

This does not prove that Crisp's assignment should alias like Ruby. It shows
that this invalid native program escaped its `check` path and failed later with
a backend error. For ruby2rust, assignment/aliasing semantics must be explicit,
and checks need an honest distinction between frontend acceptance and validated
native compilation.

Source inspection explains why probes are not full validation:
`resolve_rustc_fallbacks` emits a partial Rust probe and ignores non-borrow probe
errors; the emission pipeline also discards the returned fallback-resolution
result before building CIR. The specific causal path of this example was not
instrumented, so these are architectural observations, not a proven root cause.

## Tests: a separate emitter exposed a discrepancy

The original test created a vector, called `adjust(xs)`, and asserted its first
element. Application compilation inferred a mutable local, but test compilation
emitted `let xs` followed by `adjust(&mut xs)` and failed with E0596. Explicit
`xs mut:= ...` in the test did not repair the output. The failing source is
preserved in [mutation-test-failure.crp.txt](studies/crisp/mutation-test-failure.crp.txt).

Moving setup/mutation into an ordinary `adjusted_first()` helper and asserting
its return value succeeded: **two runtime tests and one compile-fail test passed**.
Changing the expected value from 15 to 99 produced a real assertion failure,
reported at generated `src/scores.rs:28:3`, not the original Crisp assertion.
The final fixture restores the passing expectation.

Recommendation: tests should use the same expression/statement lowering as
application code, with only the harness differing. Require explicit assertion
origins and test IDs. A successful suite does not substitute for testing the
failure-reporting and debug-test paths.

## Diagnostics: useful but inconsistent

| Deliberate error | Observed response |
| --- | --- |
| Unknown helper | E0035 with original file, line, column, caret, and import/spelling hint. |
| Invalid function syntax | E0010 with original source position and caret. |
| Passing `true` to vector helper | Raw unification/type representation, without a source position in this run. |
| Move then reuse | `check` passed; run/build reported Rust E0382. |
| Failing assertion | Generated Rust file and assertion expression. |

The compiler contains `EmitSourceMap`, but it is an in-memory offset-to-span map
used for compiler-error attribution. The Rust-error parser reads textual stderr;
its mapping lookup accepts a line and a source string rather than a generated
file identity. Multi-file error mapping therefore needs closer investigation
before reuse. This is not a native debugger integration.

For ruby2rust, retain structured rustc diagnostics, generated file identity, and
source ranges. Do not suggest that changing generated Rust is the normal fix.
Distinguish unsupported source, an incorrect declared native signature, and a
compiler defect, while preserving the detailed backend evidence.

## Actual LLDB experiment

Loaded the generated debug executable in the installed plain LLDB:

- `breakpoint set --file scores.crp --line 4`: zero locations, pending.
- `breakpoint set --file scores.rs --line 5`: resolved and stopped in `adjust`.
- Step-over advanced to the next generated Rust location.
- `frame variable` displayed `xs` as a Rust vector pointer.
- Continuing produced the expected output and exit status zero.

This establishes native debugging of generated Rust for this fixture, not
original-Crisp debugging. Rust pretty-printers were not configured or evaluated;
the pointer display is not a verdict on their capabilities. No debug-adapter or
DWARF original-source integration was found in the inspected implementation.

## Language server smoke check

Built and exercised the stdio server using JSON-RPC, without opening an editor.
Initialization advertised hover, inlay hints, and full document synchronization.
The saved valid application yielded no diagnostics. Hover over the imported
`adjust` call returned null at the tested position. Sending an unsaved edit that
replaced it with `missing_helper` still yielded no diagnostics.

Source inspection found that the server stores document buffers, but its
`CrispAnalysis::analyze` path reads the crate from disk. Buffers are used for
position conversion rather than overlaid compiler input. This explains the
unsaved-edit result. This single hover does not establish that all hover is broken.

Recommendation: prefer Roundhouse's unsaved-buffer overlay model. A language
server should analyze the text the person sees, and tie results to document
versions. Having an LSP executable is only the starting point.

## What to take forward

1. Keep the concise inference-plus-inspection experience demonstrated by
   `reveal ownership` and `reveal errors`.
2. Preserve a well-defined Ruby-compatible core; expose ownership departures
   explicitly instead of relying on familiar assignment spelling alone.
3. Prioritize one consistent lowering path for programs and tests, precise
   diagnostics, and unsaved-buffer analysis.
4. Proceed with ruby2rust's source-breakpoint/stepping/locals feasibility gate.
   Crisp did not supply an off-the-shelf solution to that requirement.
5. Next comparative study remains Ipê's application development loop, followed
   by Fable's Rust backend. Neither needs to block the implementation session.

Upstream: [repository](https://github.com/jose-compu/crisp),
[quickstart](https://github.com/jose-compu/crisp/blob/main/QUICKSTART.md),
[known limitations](https://github.com/jose-compu/crisp/blob/main/docs/KNOWN_LIMITATIONS.md).
The local source paths and raw receipts pin what was actually inspected and run;
upstream main may change.
