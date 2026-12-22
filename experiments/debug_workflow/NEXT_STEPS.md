# Debugger work: preserved, IDE expansion on hold

## User decision — December 8, 2026

Forrest does not currently want to commit to IDE debugger development. He rarely
uses a debugger when writing Ruby and wants the findings and working proof kept
so the work can resume if he changes his mind. Do not treat the earlier IDE plan
or estimates as approval to implement it. Preserve the existing prototype.

This decision concerns further debugger investment, not abandoning rustyruby or
its compile/test workflow. No new IDE integration is required by this checkpoint.

## What is preserved

- [Language direction and study index](../../docs/studies/language-and-tooling-study.md): Ruby-inspired
  native authoring, compatibility as an entry path, and the unmeasured hypothesis
  that Ruby familiarity reduces total agent development cost.
- [Roundhouse](../../docs/studies/roundhouse-tooling-findings.md): source provenance, editor queries,
  test navigation, and the distinction between mapping and native debugging.
- [Crisp](../../docs/studies/crisp-tooling-findings.md): executed inference, testing, diagnostic,
  editor, and LLDB experiments, including the failures encountered.
- [Ipê](../../docs/studies/ipe-tooling-findings.md): executed development loop and hot-swap checks,
  runtime tradeoffs, and application-state replay versus native debugging.
- [Fable](../../docs/studies/fable-tooling-findings.md): reference semantics, runtime representation,
  executed tests/interop, and original-source debugging limitations.
- [Our working walkthrough](README.md): commands,
  requirements, examples, and limitations of the synchronous LLDB prototype.
- Reusable fixtures and receipts under [studies](../../docs/studies).

The documentation, receipts, and prototype are local workspace files. At this
checkpoint they include uncommitted modifications and untracked files; their
presence on disk is not a Git commit, remote backup, or published release. No
commit or push was performed as part of this checkpoint.

## Implemented proof and validation

`rustyrb debug-build [--test] FILE.rb --out NEW_DIRECTORY` retains a native
executable, generated Rust, a versioned line map, source/artifact hashes, an LLDB
adapter, and startup commands. macOS debug-symbol bundles are retained too.

Verified on macOS arm64:

- Multi-file Ruby and native execution both print `30`.
- Passing native tests and a selected intentionally failing native test.
- A breakpoint at the original Ruby assertion and stepping into its helper.
- Ruby-aware breakpoint/step-over/step-in commands and scalar locals:
  `score = 12`, then `adjusted = 15` after the helper returns.
- Stale source rejection, unmapped breakpoint rejection, and paths with spaces.
- A Cargo-backed JSON example stopped at a Ruby line and exposed `number = 12`.
- Existing developer workflow specs: two examples, zero failures.

The automated proof lives in [verify_debug_workflow.rb](verify.rb).
Run it with Ruby 3.4+ and an LLDB installation with Python scripting. The Cargo
JSON smoke check was separate; it is not part of that verifier.

Implementation entry points:

- [debug_build.rb](../../lib/rustyruby/debug_build.rb): persistent build and manifest.
- [debugger.py](../../lib/rustyruby/debugger.py): LLDB commands, mapping, stepping, locals.
- [commands.rb](../../lib/rustyruby/commands.rb): debug compiler flags and Cargo artifacts.
- [CLI](../../bin/rustyrb) and [gemspec](../../rustyruby.gemspec): command dispatch and packaging.

Important lessons from implementation: generated closing braces must not appear
as a jump back to the Ruby method declaration; macOS symbol retention must be
tested rather than assumed; returning from a helper may stop on the caller's
call line before its assignment becomes inspectable.

This is not rewritten Ruby DWARF, a DAP adapter, or an IDE extension. Native stack
traces still show Rust. Variable inspection strips `v_` prefixes; it is not a
complete source-variable/scope model. Async stepping, Ruby expression evaluation,
collection pretty-printers, optimized code, and mixed Ruby/native extension
debugging remain unproved. The manifest uses absolute paths and is not relocatable.

## Proposed next step, only if resumed

Build a Debug Adapter Protocol adapter over LLDB and a small VS Code extension.
Extract structured operations from the current command adapter; do not parse its
console text. Keep the compiler/source map independent of the editor.

| IDE capability | Required work |
| --- | --- |
| F5 launch | Create a fresh build, validate source identity, manage process/session lifetime. |
| Gutter breakpoints | Translate source lines and maintain breakpoint IDs, replacements, and verified status. |
| Highlighted Ruby source | Translate stopped stack frames to original source paths and locations. |
| Stepping | Expose next/step-in/step-out, preserving other stops and avoiding generated machinery. |
| Variables and hover | Return source-facing names and values; start with scalars and simple variable lookup. |
| Debug one test | Pass the native filter to a test build and retain assertion mapping. |

A language server is not a prerequisite for this debugger milestone. CodeLLDB's
`sourceMap` remaps paths, not Ruby-to-Rust source locations. Direct LLDB integration
was recommended because it matches the API already exercised; a CodeLLDB backend
remains an alternative to evaluate, not an adopted implementation.

References: [DAP overview](https://microsoft.github.io/debug-adapter-protocol/overview),
[VS Code debugger extensions](https://code.visualstudio.com/api/extension-guides/debugger-extension),
[CodeLLDB manual](https://github.com/vadimcn/codelldb/blob/master/MANUAL.md).

## Estimates and smallest restart experiment

Previous planning estimate: 3–5 focused development days for a usable VS Code
prototype; 2–4 weeks for a more dependable everyday tool. These are rough,
unmeasured estimates, not commitments. Arbitrary expression evaluation and good
async debugging were excluded. The main uncertainty is how far line-level maps
and native variable names carry beyond the simple verified program.

If resumed, first re-run the existing proof against the current codebase. Then
time-box an IDE feasibility slice to roughly one day: F5, one Ruby gutter
breakpoint, correct highlighted source, and `score = 12` in Variables. Reassess
value and remaining effort before expanding it. Do not start this experiment
without renewed user direction.
