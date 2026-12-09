# ruby2rust language and development tooling study

The subsequent [async/concurrency and database direction](async-concurrency-and-database-direction.md)
records the preferred readable Rust-oriented concurrency vocabulary and the
next practical experiment: standalone SeaORM access with an ActiveRecord-style API.

**Current decision (December 8, 2026): IDE debugger expansion is on hold.**
Forrest wants the findings and existing proof retained, but has not committed
to further debugger development. See the [resume checkpoint](../experiments/debug_workflow/NEXT_STEPS.md)
for verified behavior, implementation entry points, the proposed IDE work, and
rough estimates. Earlier recommendations below are research context, not an
instruction to resume automatically.

Recorded December 7, 2026. This document records direction from the design
conversation, research findings, and proposed acceptance criteria. It does not
claim that proposed tooling exists or assign work to the other running session.

## Goal and decisions

The immediate goal is to develop ruby2rust programs from scratch with the
expected development cycle: write code, compile, test, and debug in the source
language. Standalone applications using Rust libraries are the primary design
target. Warp and Loco are motivating examples; whole-Rails-app conversion is
Roundhouse's separate use case. Accelerating selected existing Ruby methods
through native extensions remains a valuable possible entry path.

Ruby syntax is not a ceiling. Use Ruby's concise, familiar expression for common
application logic and design explicit syntax for Rust-specific concepts when it
helps. Preserve familiar Ruby behavior in the compatible core. Where behavior
departs, make the distinction visible and make conversion from existing Ruby
straightforward. No particular new syntax has been selected.

Developer tooling is part of the language, not a final layer to add after syntax
and code generation. Successful compilation alone does not establish readiness
for ordinary application development.

The first [ruby2rust development-loop proof](../experiments/debug_workflow/README.md)
now provides persistent `debug-build` artifacts and Ruby-aware LLDB commands.
Its executed verifier covers a multi-file native program, passing and failing
tests, an original-source assertion breakpoint, helper stepping, scalar locals,
and stale-source rejection. This is a synchronous command-line prototype, not
an IDE adapter or complete Ruby-native debug metadata.

## Study order

### 1. Roundhouse: source origins and development tools

The [Roundhouse tooling findings](roundhouse-tooling-findings.md) contain the
completed first source study, executed map-consumer check, and proposed next
steps for ruby2rust. Native source debugging remains unverified.

Inspected local reference commit `7e73ab520`, dated December 3, 2026. These are
source/documentation findings, not a fresh execution of its debugger or tests.

- Its [language-server client](../reference/roundhouse/editors/vscode/README.md)
  documents inferred-type hovers, inlay hints, diagnostics, references,
  definitions, and controller request-chain traces. Request traces are static
  explanations, not paused runtime debugging.
- Its [TypeScript source maps](../reference/roundhouse/src/emit/typescript/sourcemap.rs)
  serialize generated positions and original spans as Source Map v3, including
  Ruby/ERB source content.
- Its [Spinel source markers](../reference/roundhouse/src/emit/ruby/source_markers.rs)
  preserve original Ruby/ERB positions through lowered Ruby. The documented
  Spinel path uses C line directives for native source locations. This is a
  useful multi-stage mapping precedent, not a Rust debugging implementation.
- Its [browser Studio](../reference/roundhouse/wasm/studio/README.md) documents
  an edit/recompile/run loop and translated Minitest results that navigate to
  original test declarations. Exact failing-assertion navigation is deferred.
- Its [compare oracle](../reference/roundhouse/docs/guide/verifying.md) compares
  live Rails responses with the translated application independently of
  translated tests.

No original-Ruby breakpoint/stepping integration was found in the inspected Rust
emitter or editor integration. This is a bounded search finding, not proof that
no such work exists elsewhere or in later commits.

Study output: identify how source spans survive lowering, how synthetic code is
represented, and which mapping tests and editor conventions we can reuse.
Reference checkouts are optional and ignored; upstream is
[rubys/roundhouse](https://github.com/rubys/roundhouse).

### 2. Crisp: inference, diagnostics, and inspection

The [executed Crisp study](crisp-tooling-findings.md) records the native program,
test and diagnostic experiments, LLDB session, and language-server smoke check.
Inference inspection was useful; original-source debugging was not demonstrated.

[Crisp](https://github.com/jose-compu/crisp) documents compact source compiled to
Rust, separate type and ownership analysis, build/test commands, an LSP, and a
`reveal` tool showing inferred decisions and generated Rust. Its specification
remains a draft and its documented generic/trait coverage has limitations.

Study output: run a small program, inspect borrowing/copying decisions, introduce
an error, and evaluate whether diagnostics remain in the source language.
Investigate original-source debugging explicitly; it has not been verified.
Consider extending `ruby2rust explain` with inferred types and ownership rather
than merely displaying generated lines.

### 3. Ipê: the application development loop

The [executed Ipê study](ipe-tooling-findings.md) records scaffolding, native
builds, test failures, structured diagnostics, live web hot-swap checks, and
the distinction between application-state replay and native source debugging.

[Ipê](https://github.com/ipe-lang/compiler) documents an Elm-inspired language
emitting Rust, scaffolding, development watching, integrated documentation, and
Rust-crate interfaces. Its README flags ongoing review. Hot-reload and interop
claims have not been exercised here.

Study output: understand what is compiled versus interpreted or hot-swapped in
development, which edits require rebuilding, and whether development and release
execution preserve the same semantics. Evaluate test and debug workflows, not
only rebuild speed.

### 4. Fable: mapping an expressive language onto Rust

The [executed Fable study](fable-tooling-findings.md) records native and .NET
reference execution, shared-mutation behavior, Rust crate interop, Cargo tests,
diagnostic boundaries, and the Rust source-map limitation.

[Fable](https://fable.io/docs/) lists its F#-to-Rust target as alpha. Study its
representation of functional values, closures, errors, ownership, and crate
boundaries. Do not infer Rust capabilities from its established JavaScript
source-map support.

Study output: identify reusable lowering and interoperability ideas, plus any
demonstrated original-source native debugging support.

## Compile, test, debug acceptance criteria

These are proposed criteria for coordinating implementation, not an assertion
that every item must ship in the first milestone.

| Area | User-visible outcome | Evidence |
| --- | --- | --- |
| Create | Start a multi-file application with documented dependencies and commands. | A fresh project builds without editing compiler internals. |
| Compile | Check and build with errors pointing to original source spans. | Introduce syntax, type, and unsupported-operation errors; verify locations and actionable messages. |
| Run | Run with arguments, environment, working directory, and exit status handled consistently. | Exercise a CLI and a framework-backed application. |
| Test | Discover tests, run one test or a suite, and identify original failing assertions. | Intentionally fail an assertion and navigate to its source. |
| Debug | Set a source breakpoint, inspect locals, and step into/over a helper. | Demonstrate against a compiled executable, not a Ruby fallback. |
| Debug tests | Launch one failing test under the same source debugger. | Stop at its assertion or application helper and inspect inputs. |
| Explain | Inspect inferred types, ownership choices, and generated Rust. | Explain a borrowed value and an owned/copied value accurately. |
| Diagnose | Map application stack frames while retaining native library frames. | Trigger a runtime failure; distinguish user code from generated machinery. |

Initial debugger feasibility gate: a synchronous multi-file program and one
failing test, with source breakpoints, stepping, and readable locals. Then prove
the same workflow in a web handler. Async stepping, conditional expressions,
optimized builds, and mixed Ruby/native extension debugging need separate gates.

An editor language server should grow alongside this work: syntax support,
diagnostics, inferred-type hover, completion, and navigation. New syntax cannot
be assumed to work unchanged with existing Ruby editor tooling.

## Source mapping architecture to investigate

Current foundations include `Program::Result` mappings and `Application#result`
source locations, used by `ruby2rust explain`. They are not a complete debugger.

Proposed path:

1. Preserve file/line/column spans, source variable identities, scopes, and
   synthetic-code boundaries through the compiler.
2. Emit a versioned map alongside the generated Rust, tied to the exact sources
   and build so stale maps cannot silently identify the wrong location.
3. Build with native debug information and a debugging-appropriate optimization
   level. Keep this separate from performance measurements of release builds.
4. Prototype an adapter over LLDB that translates breakpoints and stack locations
   and implements source-aware stepping and variable presentation.
5. Keep generated Rust available as an explicit inspection/stepping destination.

The synchronous LLDB command-adapter experiment has now passed; see the
[walkthrough](../experiments/debug_workflow/README.md). IDE/DAP integration remains
proposed and is currently on hold. A line
map alone does not implement source-language expression evaluation, variable
reconstruction, async stepping, or optimized-away locals. CodeLLDB's `sourceMap`
setting remaps file paths; it is not a cross-language source map.

References: [Rust debug information](https://rustc-dev-guide.rust-lang.org/debuginfo/intro.html),
[CodeLLDB manual](https://github.com/vadimcn/codelldb/blob/master/MANUAL.md),
[Cargo profiles](https://doc.rust-lang.org/cargo/reference/profiles.html).

## Research question: does Ruby familiarity reduce agent cost?

Hypothesis: most typical application code can use familiar Ruby constructs,
allowing agents to reuse existing Ruby knowledge while learning a smaller set of
native concepts. This is plausible but has not been measured for ruby2rust.

[Bumi](https://bumi.thuron.net/index.html) pursues concise Rust-targeting source
for model authors. Its published experiment reports that unfamiliar-language
context and repair costs outweighed source concision in that setting. This does
not establish that agents generally write poor Rust or that ruby2rust will have
the same outcome. It motivates measuring the complete task cost.

Compare equivalent feature and debugging tasks in ordinary Rust, the compatible
Ruby subset, and an extended ruby2rust prototype. Hold model, task requirements,
and independent acceptance tests constant. Count language-reference context,
generated code, tool calls, repair rounds, and total tokens through passing
tests. Record handwritten adapter work separately. Check runtime behavior and
performance so concise code does not hide copying or shared-state costs.

Specifically measure whether failures concentrate at ownership, mutation,
concurrency, and crate boundaries. Familiar syntax with surprising semantics may
erase the intended advantage. Recognizable explicit extensions may preserve it.

## Coordination with the implementation session

The other running session's stated objective is sufficient tooling to author
new ruby2rust programs through compile, test, and debug. This study supports that
objective; it should not turn into a prerequisite for implementing every Rust
feature or redesigning the entire language.

Use concrete programs and the acceptance criteria above to identify missing
capabilities. Record implemented behavior separately from proposals. Start with
Roundhouse and Crisp findings, and keep the original-source debugging experiment
early enough to influence compiler representation choices.
