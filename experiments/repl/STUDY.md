# Rust REPL engines as a rustyruby backend

Studied December 8, 2026. The assumed candidates are **Evcxr** and **IRust**;
Forrest referred to two existing Rust REPL projects without naming them. The
initial study inspected source/documentation without executing either engine.
A subsequent [thin-wrapper prototype](README.md) now executes
real Evcxr 0.23.0 with Ruby submissions and persistent scalar state. It uses the
existing executable's IDE-mode markers rather than a new library helper.

## Recommendation

Prototype against Evcxr's library API rather than building persistent native
execution from scratch. Retain IRust as a useful example of terminal UX and an
accumulated-program playground, but do not describe replayed source as persistent
live state. A database-oriented console must not silently repeat earlier effects.

Inspected revisions:

- Evcxr: `c11b6ba6e398ba10f75f63a66f6ddbcfaf9871ec`.
- IRust: `5bf16a743c5460b1b96951f691cb8aa677e800c0`.

## Why they are different

Evcxr exposes `EvalContext` and a higher-level `CommandContext`, not just an
interactive terminal executable. Its documented architecture compiles submitted
code into dynamically loaded libraries, executes it in a subprocess, and stores
live variable values for subsequent evaluations. Its embedding example evaluates
separate declarations and mutations against one context. The runtime hook at
helper-process startup is required by that API and must not be omitted.

IRust also has a reusable `irust_repl` crate. In the inspected `eval_inner` path,
it inserts an evaluation into a saved body, writes the accumulated program,
builds it, and starts the executable anew. This is a different contract: earlier
statements in that body execute again. It is useful for editing/re-running a
program, but not the default semantics we want for an IRB-like database console.

Both projects have dependency-management and async-runtime facilities. Evcxr's
docs describe Cargo dependencies, local crate paths, async/await with Tokio, and
variable inspection. IRust has dependency commands, executor selection, source
editing, and debugger integration. These are documented/source-inspected
capabilities, not verified rustyruby integrations.

## Proposed integration

```text
Ruby prompt and multiline input
            |
incremental rustyruby compilation
            |
structured request to a Rust helper process
            |
Evcxr EvalContext / CommandContext
            |
persistent native state, output, diagnostics
```

A small Rust executable could expose a framed protocol such as JSON Lines over
stdio, with separate handling for user stdout/stderr. The Ruby CLI would retain
the source-language interface. Do not parse an interactive terminal's prompts or
allow user output to masquerade as protocol responses.

This saves us implementing dynamic-library loading, much of live-state retention,
and native evaluation process management. It does not remove the need for a
session-aware compiler frontend.

## Work still belonging to rustyruby

- Keep local names, inferred types, helper definitions, and bindings across inputs.
  Prism needs the previous local-name scope when parsing another submission.
- Emit only the new executable work, plus required definitions; do not resend
  earlier statements that already performed effects.
- Define redefinition behavior and commit frontend state only after an accepted
  submission. Execution failures may still have effects and cannot generally be
  rolled back.
- Preserve array aliasing across submissions. Whole-file analysis currently sees
  aliases in advance; a REPL can encounter a new alias after a value already exists.
- Render the final value and provide source-facing `\type` / `\rust` explanations.
- Translate engine/compiler diagnostic positions through submitted Rust back to
  the original Ruby input.
- Manage and package the Rust helper, its version, and its compatible toolchain.

The inspected Evcxr workspace requires Rust 1.98. rustyruby currently accepts a
working Rust 1.92+ toolchain and installs 1.98.1 when bootstrapping one. A REPL
backend would therefore need its own version check; ordinary compilation and REPL
execution should not be assumed to have the same toolchain floor.

## Limitations to exercise, not hide

Evcxr documents restrictions on persisted variables borrowing other persisted
variables. Its implementation also reports variables lost when their types are
redefined. A crashed/aborted execution subprocess loses variable state. These
are meaningful differences from an unrestricted Ruby session. Do not work around
them by silently leaking memory or replaying previous effects.

Native compilation still occurs, so input latency must be measured. Dependency
loading and larger crates can be much slower than simple arithmetic. Existing
Rust completion cannot simply be presented as Ruby completion.

## Smallest useful spike

Test raw Evcxr first: declare a counter, increment it across submissions, and
append to a temporary file exactly once. Evaluate another expression and verify
the earlier file append was not repeated. Then exercise compile-error recovery,
one local Rust dependency, function redefinition, and a controlled runtime error.

If that passes, connect a minimal Ruby session: assignments, numeric expressions,
and one helper function. Verify values survive while the same statements are not
executed twice. That is a better feasibility gate than investing in history,
completion, or a polished terminal before the state contract works.

## Follow-up: classes and redefinition

Executed two raw Evcxr 0.23.0 sessions with Rust 1.98.1 after the scalar frontend
proof. These are backend experiments, not class support in `rustyrb repl`:

| Operation | Observed result |
| --- | --- |
| Define `Counter { value: i64 }`, create `c` with value 12 | Instance persisted across evaluations. |
| Define free function `score(&Counter)` multiplying by 2 | Returned 24. |
| Replace that free function with multiplication by 3 | Returned 36 using the same retained `c`. |
| Add a new inherent `bonus` method using the existing field | Returned 17 on retained `c`. |
| Redefine Counter to add another field | Evcxr reported `c` lost because its type changed; using it failed. A newly constructed instance worked. |
| In a separate session, add a second `impl Counter` redefining `score` | Rust duplicate-method/ambiguous-call errors; the earlier implementation remained and the old caller still returned 24. |

Local execution transcripts are retained in `target/repl-redefinition-study.txt`
and `target/repl-method-redefinition-study.txt` (ignored artifacts). This table
preserves their substantive results independently of those temporary artifacts.

The object compiler emits a Rust struct for fields and free functions taking
`this: &O_Class` for Ruby methods. One-time class support is now implemented in
the frontend: the compiler exposes individual generated definitions, and the
REPL sends only additions while requiring prior definitions to remain unchanged.
This retains live instance types when another method is first called or another
class is constructed. Multiple instances/classes, readers, method-to-method
calls, and helpers receiving objects have been verified against real Evcxr.

Class reopening and method replacement remain unsupported by design. They would
still need class-definition merging and compatibility rules; the successful
backend experiments above do not imply that the frontend implements them.

Possible later policy: preserve live instances for compatible method-only edits;
reject field/type-layout changes before submitting them to Evcxr and require an
explicit reset/recreation. Do not silently drop instances or rerun constructors.
Automatic instance migration would be a separate feature, not part of the thin
wrapper proof. Method parameter/return-type changes also require checking callers.

## Collections and interactive usability

The next increment retains homogeneous arrays and hashes using shared local
storage. Live Evcxr checks cover direct aliases, mutation, rebinding, lookups,
defaults, and iteration without replaying earlier side effects. The frontend
captures each submission's last result in a private, versioned local; `_` resolves
to the previous successful result without forcing a single static result type.
The compiler supplies inspection code separately from the executable body so
displaying a value does not rerun its producing expression.

`puts` is now a nil-valued expression in the application compiler, including in
method tails. Terminal editing belongs to the Ruby frontend: Reline supplies
Emacs keybindings and persistent submission history while Evcxr's own readline
remains disabled. Real PTY checks verify editing and history after restarting.
See the [REPL guide](README.md) for supported operations and remaining limits.

## Sources

- [Evcxr library API](https://docs.rs/evcxr/latest/evcxr/)
- [Evcxr architecture](../../reference/evcxr/evcxr/HOW_IT_WORKS.md)
- [Embedding example](../../reference/evcxr/evcxr/examples/example_eval.rs)
- [Evcxr common usage and restrictions](../../reference/evcxr/COMMON.md)
- [IRust evaluation](../../reference/irust/crates/irust_repl/src/lib.rs)
- [IRust executable launch](../../reference/irust/crates/irust_repl/src/cargo_cmds.rs)
- [IRust user interface](https://github.com/sigmaSd/IRust)
