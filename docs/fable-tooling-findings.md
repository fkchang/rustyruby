# Fable Rust backend: executed study

December 8, 2026. Executed NuGet Fable **5.28.0** with Fable.Core **5.6.1**,
.NET SDK **10.0.404**, and Rust **1.98.1** on macOS arm64. Inspected main commit
`2482795b2b524b9d7d2bbebb8e0f5869065dd83e` and the runtime bundled with the installed
compiler. Main and the installed package are not assumed to be identical.

## Finding for ruby2rust

Fable demonstrates that an established expressive language can preserve familiar
semantics while compiling to Rust. It does so partly through a compatibility
runtime, not by requiring source programs to adopt Rust ownership semantics.
That is relevant to Ruby migration, but it brings representation and safety
decisions that must remain explicit in ruby2rust's design.

The developer workflow is strongest at the existing-language frontend and the
native build/test backend. Original-source native debugging remains a gap in
the tested path. The installed compiler calls its Rust target **alpha**. Online
documentation is inconsistent about alpha versus beta, so do not infer maturity
from a single status table.

## Setup and fixture

.NET was not initially installed. Installed its SDK and the Fable tool under
ignored `reference/fable-tools`, rather than adding them to the system PATH.
.NET/NuGet also populated their normal user caches; first-run .NET reported
creating an HTTPS development certificate, which this study did not trust.
No Fable compiler source was modified.

The [fixture](studies/fable/fable-study.fsproj) contains two F# modules:

- An array mutation helper and a second reference to the same array.
- A record, a list transformation, and a discriminated union.
- A typed `Emit` binding to the Rust `regex` crate, with a .NET implementation
  for a reference run.
- Two functions marked to emit Rust `#[test]` attributes and native assertions.

The Cargo manifest was authored separately and points to the generated entry
file and bundled Fable runtime. This is a two-tool workflow: Fable emits Rust,
then Cargo builds/runs/tests it. The official Rust getting-started flow has the
same structure. Fable also exposes command chaining and watch integration, but
watch mode was not exercised here.

From the fixture directory, with the tools available:

```sh
dotnet restore
fable . --lang rust --sourceMaps
cargo run
cargo test
cargo test aliasTest
dotnet run
```

Use the versions above to reproduce this experiment. [Receipts](studies/fable/receipts.txt)
preserve outputs, including deliberately failing variants. The final fixture is
restored to the passing form. The full upstream regression suite was not run.

## What executed successfully

Both the .NET reference program and the native Rust executable printed:

```text
alias=15
valid=true
accepted=12
```

Both native tests passed. Filtering with `cargo test aliasTest` ran one test and
filtered out the other. Changing the expected alias result from 15 to 99 caused
one test to fail with the actual/expected values and a nonzero exit status.

This validates this fixture's behavior, not general F# compatibility or runtime
performance. The .NET run exercised the application, not a separately configured
.NET test runner. Upstream's Rust test workflow contains .NET and Cargo test legs;
those broader suites were source-inspected only.

## Representation: familiar semantics have machinery

The source assigns `alias = xs`, mutates `alias`, then reads `xs`. Generated Rust
uses `Domain::adjust(xs.clone())`, and the original array observes the mutation.
Here `.clone()` clones the reference-counted array handle rather than producing
an independent vector. This is why the observed result remains 15.

The bundled runtime represents arrays as `LrcPtr<MutArray<T>>`; `MutArray` wraps
a mutable cell containing `Vec<T>`. `Lrc` selects `Rc` normally and `Arc` under
the `atomic` feature. The fixture's records and discriminated unions also use
`LrcPtr` wrappers; list values use the runtime's list representation. Pattern
matching becomes an ordinary Rust `match` over the underlying enum.

For ruby2rust, this is a concrete compatibility strategy, not an automatic
recommendation to wrap all values. Reference counting, allocations, and wrapper
boundaries should be distinguished from direct-value/borrowed representations.
We did not benchmark these costs. An explain tool should distinguish a shared
handle clone from a deep data copy.

Safety is also a separate design question. The inspected bundled `Mutable.rs`
uses `UnsafeCell`, exposes mutation through `get_mut(&self)`, and contains
unconditional unsafe `Send`/`Sync` implementations with comments acknowledging
thread-safety work. This study did not demonstrate an exploit or perform a
soundness audit. It does establish that the runtime carries obligations outside
ordinary Rust borrow checking. Do not infer source-language ownership or
concurrency guarantees merely because its generated program compiles with rustc.

Sources in the optional checkout:
[NativeArray](../reference/fable/src/fable-library-rust/src/NativeArray.rs),
[Native](../reference/fable/src/fable-library-rust/src/Native.rs),
[Mutable](../reference/fable/src/fable-library-rust/src/Mutable.rs).
These representation details were also checked in the installed package's runtime.

## Rust interoperability: explicit escape hatches

The tested binding has an F# string parameter and boolean return type, and emits
a `regex::Regex::new(...).unwrap().is_match(...)` expression. It worked with the
crate added to Cargo.toml. The fixed regex is a fixture choice; this is not an
error-handling design for arbitrary user-supplied patterns.

The inspected core also exposes target imports and attributes for borrowing,
pointer representation, async, extern functions, and Rust attributes. These are
useful examples of extending an established source language explicitly rather
than disguising all native operations as ordinary library calls. Only the Emit
binding and outer test attribute were exercised here.

Changing the binding to a nonexistent Rust method still transpiled successfully;
Cargo then reported E0599 at generated `Program.fs.rs`. The F# signature checks
the source call but does not validate arbitrary embedded Rust. ruby2rust should
include native binding validation in its compile workflow and map failures back
to the binding declaration or call where possible.

Sources: [Rust attributes](../reference/fable/src/Fable.Core/Fable.Core.Rust.fs),
[interop helpers](../reference/fable/src/Fable.Core/Fable.Core.RustInterop.fs),
[upstream interop examples](../reference/fable/tests/Rust/tests/src/InteropTests.fs).

## Diagnostics and tests

| Injected failure | Observed reporting |
| --- | --- |
| Boolean passed to array helper | F# errors with original `Program.fs` ranges. The surrounding printf produced an additional type error. |
| `System.GC.Collect()` | Fable rejected the unsupported API at its original F# location. |
| Wrong native test expectation | Cargo reported values and generated `Domain.fs.rs:70:26`. |
| Invalid Rust binding | Cargo reported the invalid method at generated `Program.fs.rs`. |

This division is useful: frontend diagnostics preserve the author's language;
native failures still expose the translation boundary. ruby2rust should join
those experiences rather than leaving users to correlate them manually.

Tests in this fixture use normal application functions and native Rust test
attributes. Upstream also recognizes its `FactAttribute` convention and runs
Cargo tests. Reusing native test infrastructure is attractive; assertion source
mapping and original-language debug launch still need additional work.

## Source maps and native debugging

Transpiled with `--sourceMaps`. No `.map` files were generated in the study
project. The inspected Rust writer implements `AddSourceMapping` as a no-op;
the Rust AST printer's `SourceMap` type is an empty stub, not a native debug map.
The generic CLI flag therefore does not establish Rust-source mapping support.

The repository's VS Code configuration named "Quicktest - Rust" launches the
.NET Fable compiler using `coreclr`. It is useful for compiler development,
not evidence of an F#-source debugger for the emitted Rust executable.

Sources: [Rust writer](../reference/fable/src/Fable.Cli/Pipeline.fs),
[Rust printer](../reference/fable/src/Fable.Transforms/Rust/RustPrinter.fs),
[AST state](../reference/fable/src/Fable.Transforms/Rust/AST/Rust.AST.State.fs),
[launch configurations](../reference/fable/.vscode/launch.json).

Executed LLDB against the native executable: the breakpoint at `Domain.fs:9`
remained pending with zero locations. The breakpoint at `Domain.fs.rs:58`
resolved, stopped in `adjust`, and step-over advanced through generated Rust.
Continuing completed successfully. Variable inspection showed the `Rc` wrapper's
pointer fields; this installed LLDB warned that it lacked a Rust language plugin.
Rust pretty-printers were not configured or evaluated. The full session is in the
receipts. Generated filenames containing `.fs` do not establish F# source mapping.

## What this adds to the earlier studies

- Roundhouse: preserve provenance and share analysis between tools.
- Crisp: expose inferred ownership and errors; verify the full check/build/test
  contract rather than trusting an inference summary.
- Ipê: integrate the development loop, with explicit runtime tradeoffs for reload.
- Fable: an established source language can retain its semantics on Rust through
  a runtime; explicit target features and native bindings provide an escape hatch.

The recommendation after these four studies is to stop broad comparison for now
and prove ruby2rust's own end-to-end development experience with one small
multi-file program. Start with source provenance, consistent test lowering,
mapped failures, a source breakpoint, helper stepping, and readable locals.
Keep compatibility/runtime choices separate from explicit native ownership
features, and make their costs inspectable. This is a recommendation for the
implementation session, not authorization claimed for a compiler rewrite here.

Upstream: [Fable](https://github.com/fable-compiler/Fable),
[Rust setup](https://fable.io/docs/getting-started/rust.html).
