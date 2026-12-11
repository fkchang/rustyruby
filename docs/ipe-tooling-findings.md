# Ipê: development loop study

December 8, 2026. Executed the macOS arm64 `ipe-v0.7.5` release (tag
`2ed6c1eb675b7db9a77b0e6e34db7be279929a27`). Inspected source at main commit
`a3d6e14dc476e3febe5a134154fb2f8622a837e6`, with targeted comparisons against the
release tag. These are distinct revisions, although both report version 0.7.5.

## Conclusion for rustyruby

Ipê's strongest lesson is an integrated development product: scaffolding,
version-matched documentation, structured diagnostics, runnable tests, and a
watcher that keeps the last working app available. Its live reload mechanisms
are real in the tested web example, but they depend on a framework/runtime design
that makes selected application behavior replaceable as data. They are not free
benefits of emitting Rust.

Its application-state debugger is a useful additional concept, not a substitute
for the source breakpoints, local variables, and stepping rustyruby needs.

## Setup and evidence

Downloaded the release archive into ignored `reference/ipe-tools`, without
running its installer or changing the default Rust toolchain. Scaffolded a script
and served web counter with `ipe init`. Initial native compilation refused the
host's Rust 1.92.0 with IPE-E0014 and an actionable toolchain explanation. Rustup
installed the checkout's pinned 1.98.1 toolchain and configured components when
invoked there; subsequent study builds explicitly selected it with
`RUSTUP_TOOLCHAIN=1.98.1`. The default toolchain was not changed.

The optional source-index helper built but could not open its absent index DB;
source investigation continued with direct searches and reads. No Ipê source was
modified. The study did not run `ipe health`, which can change global Cargo
settings. [Execution receipts](studies/ipe/receipts.txt) preserve the bounded runs.

To recreate the starting points with that release:

```sh
ipe init ipe-study script
ipe init ipe-web-study web
cd ipe-study
ipe type-check
RUSTUP_TOOLCHAIN=1.98.1 ipe dev run
```

The test program was copied from upstream
`examples/shapes/script/test-suite/src/Main.ipe` into the script project's
`tests/Main.ipe`. The watcher ran with `ipe dev watch --port 18763`. Experimental
source edits were restored, and the study server was stopped afterward.

## Create, compile, test, diagnose

| Experiment | Observed result |
| --- | --- |
| Script scaffold | Created source, package configuration, and an agent authoring guide. |
| Typecheck greeting | Passed without a native build. |
| Native build/run | Built and printed `Hello, world!` using the pinned toolchain. |
| Test before adding tests | Exit zero with `{"result":"no-tests"}`; distinguish this from passing tests. |
| Six-case test suite | Six passed; exit zero with `{"result":"passed"}`. |
| Wrong expected result | Five passed, one failed; named test and `expected 99 but got 4`; nonzero exit. |
| `Io.println 42` | JSON diagnostic with code, readable message, file, byte range, line/column range, hint, and explanation command. |
| `Debug.todo` in script | Native execution exited nonzero and reported `Main.ipe:10` with the supplied marker. |
| `ipe doc Test.equal --plain` | Returned the signature from documentation bundled with the tool. |

These tests use ordinary language values and functions. `Ipe.Test` defines a
tree of tests and returns `Passed` or `Failed String`; a runner executes the tree
and sets the process exit code. The inspected representation does not itself
carry an assertion source span. Our failure named the test and values, not an
exact original assertion location. Also, `--json` test output included the human
test summary before the JSON verdict; do not assume the entire stream is one
JSON document.

For rustyruby: provide version-matched discoverable documentation and structured
diagnostics, distinguish no-tests from tests-passed, compile tests through normal
language semantics, and preserve source spans in assertion results.

## Live watcher experiments

After the scaffolded web counter finished its initial native build:

1. Changed the static title from `Ipê counter` to `Study counter`. The watcher
   reported an appearance hot-swap, the fresh HTTP response contained the new
   title, and the native server PID stayed unchanged.
2. Changed the increment arm from `model.count + 1` to `model.count + 2`. The
   watcher reported an update-arm hot-swap without a rebuild; the server PID
   again stayed unchanged. This establishes acknowledgement and process
   continuity, not the end-to-end counter result: no click/state assertion was
   performed for this edit.
3. Introduced `model.count + "bad"`. The watcher produced a source-located type
   error, kept the same server PID, and HTTP still returned 200. The title check
   for the original title was false in that response; this run does not prove
   source restoration and runtime overlay state are synchronized.

The title and increment acknowledgement checks each completed in under a second
in this one warm local run. This is not a general build benchmark or latency
guarantee. Initial compilation, dependency resolution, and other host activity
were not controlled. No browser interaction, SSE-client repaint assertion,
state-preservation assertion, or release parity benchmark was run.

## How hot swapping works, and what it costs

The guide describes appearance-only changes, but the README and implementation
also include supported behavior changes. Even the classifier's opening comment
is narrower than its later code. Treat source and executed behavior as the
evidence instead of assuming those descriptions are interchangeable.

- The emitter hoists appearance into literal tables and structured static view
  descriptions. The watcher compares generated projects and sends supported
  changes to the running app rather than replacing arbitrary machine code.
- The classifier also recognizes transition, initialization, subscription,
  command-wiring, and additive message-set data. Unsupported changes fall back
  to native rebuilds. This list is source-inspected, not an executed test of
  every patch category.
- The emitted counter's increment calls `apply_transition_hot` with baked JSON
  describing a field, an `IntAdd` operation, and operand 1. The runtime decodes
  that description, serializes the model to a JSON object, applies the operation,
  and decodes it back to the model type.
- The documented implementation uses this transition-data path in production
  too, with development replacement disabled. It is a restricted data-driven
  evaluator, not a general interpreter for arbitrary Ipê source. Other program
  code still compiles to native Rust.

This makes a useful tradeoff visible: common development/release machinery can
reduce semantic divergence, but serialization and runtime dispatch have costs.
We did not benchmark those costs. Do not describe this mechanism as equivalent
in performance to a direct Rust field assignment, or as arbitrary Rust hot reload.

Relevant inspected sources under the optional reference checkout:

- [watch loop](../reference/ipe/src/ipe-cli/src/watch.rs)
- [patch classifier](../reference/ipe/src/ipe-cli/src/hot_classify.rs)
- [literal tables](../reference/ipe/src/runtime/rust/src/literal_table.rs)
- [transition evaluator](../reference/ipe/src/runtime/rust/src/web/transition.rs)

The patch classifier matched the release tag in the inspected diff. The watch
loop and some runtime code differed between main and the release; executed
behavior in this report refers to the release binary and its bundled runtime.

## Debugging means two different things here

`--debugger` enables an in-app model/message history interface. The inspected
[core](../reference/ipe/src/runtime/rust/src/debugger/mod.rs) stores a bounded
message history and a base model; it reconstructs previous state by applying
`update` while discarding commands so effects are not fired again. UI overlays,
recording, and replay build on this architecture.

That is particularly relevant to functional state-driven UI programs. It is
not a machine-level debugger: it does not inherently stop within an arbitrary
function, inspect its locals, or step through foreign Rust code. The history
interface was source-inspected, not interactively exercised in this study.

The emitted development Cargo manifests in our runs set `debug = 0`. Despite
the word "development", these default artifacts are not configured for ordinary
native source-level variable debugging. No original-Ipê LLDB/DWARF/debug-adapter
integration was found in the bounded backend/LSP search. No LLDB experiment was
performed here. The verified `Debug.todo` source location is a narrower runtime
diagnostic capability, not evidence of breakpoint support.

## Recommendations for rustyruby

1. Adopt a coherent create/check/build/run/test workflow, integrated explanation
   commands, and stable diagnostic records. These help both humans and agents.
2. Keep the last successful program running after a rejected edit, and make its
   relationship to the current source visible. A source debugger must know
   which executable and source snapshot it is using.
3. Preserve separate fast-development and full-debug profiles. Faster builds
   must not silently remove the debug information required by our debugger.
4. Explore appearance-only UI patching later where a framework naturally
   supports it. Do not make broad behavior hot-swapping a prerequisite for the
   first complete compile/test/debug experience.
5. Treat message/state replay as complementary domain tooling for future
   Ratatui or web apps. Keep the source-breakpoint feasibility gate independent.
6. Measure the runtime cost of any data-driven lowering we consider adopting.
   Compiling the runtime to Rust does not remove serialization and dispatch costs.

Next study: Fable's Rust backend, focusing on its representation and interop
choices and any concrete original-language debugging support.

Upstream: [Ipê](https://github.com/ipe-lang/compiler),
[release](https://github.com/ipe-lang/compiler/releases/tag/ipe-v0.7.5).
