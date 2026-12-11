# Roundhouse tooling study

December 7, 2026. Source inspected: local Roundhouse reference commit
`7e73ab520` (December 3). This is a source study with a small executed map-consumer
check, not an end-to-end validation of Roundhouse's toolchain.

## Finding

Roundhouse supplies a useful architecture for source provenance, editor analysis,
and test navigation. It does not supply a verified Ruby-to-Rust source debugger
we can adopt. The immediate lesson is to make original-source information a
shared compiler capability, then implement editor and debugger consumers over it.

## How source identity survives

1. [span.rs](../reference/roundhouse/src/span.rs) defines `FileId` and byte-range
   `Span { file, start, end }`. A source registry stores both paths and the text
   those offsets address. File zero marks synthetic input. Line indexes avoid
   rescanning entire files for every emitted mapping.
2. [expr.rs](../reference/roundhouse/src/expr.rs), `Expr::inherit_span`, gives
   synthesized nodes the nearest enclosing real span, while preserving real
   child spans. Lowering therefore retains attribution when wrapping source
   expressions in generated operations.
3. [erb.rs](../reference/roundhouse/src/erb.rs), `translate_spans`, converts
   compiled-template Ruby offsets back to original ERB immediately after ingest.
   Tag code maps by offset; generated glue and escaped text use clamped positions.
   Mapping precision is therefore not uniformly exact.
4. The [TypeScript printer](../reference/roundhouse/src/emit/typescript/printer.rs)
   records generated line/column positions as it writes spanned nodes. Mapping is
   produced during emission rather than reconstructed by searching output text.
5. The [serializer](../reference/roundhouse/src/emit/typescript/sourcemap.rs)
   emits Source Map v3 with embedded source text. At duplicate generated
   positions, the last/innermost span wins. Synthetic and out-of-range file IDs
   are skipped. The map's `names` array is empty: this is location mapping, not
   source-variable reconstruction.

For rustyruby: use file identity and ranges internally, with explicit conversion
at each consumer boundary. Keep source snapshots tied to a build. Preserve both
the originating span and whether an operation was generated: inheriting a span
is useful for explaining an error, but insufficient to decide whether a debugger
should stop there. This is a proposed improvement, not Roundhouse behavior.

## Editor architecture

[ide.rs](../reference/roundhouse/src/ide.rs) exposes protocol-independent queries
over typed, pre-lowering analysis. Its callers include LSP and agent-facing
interfaces. Queries find the tightest typed node at a position; the module
explicitly cautions against querying a lowered tree as though it were the user's
buffer. LSP position conversion uses UTF-16 code units.

[lsp.rs](../reference/roundhouse/src/lsp.rs) overlays unsaved buffers on disk
input. It retains the last good analysis while a debounced background worker
re-analyzes the app. This enables responsive queries with an explicitly stale
snapshot tradeoff. It supports hover, hints, completion, definitions, references,
diagnostics, and request-trace CodeLens. Request tracing is static analysis.

For rustyruby: share an analysis/query API among CLI `explain`, editor tooling,
and agent tools. Preserve a source-oriented analysis snapshot separately from
lowered output. Version queries and diagnostics so unsaved edits are not confused
with the executable being debugged. Incremental compilation need not precede a
useful first editor implementation; measure full-analysis latency first.

Coordinate caution: Roundhouse's general source positions and TS printer count
Unicode scalar characters, whereas its LSP conversion explicitly counts UTF-16.
Do not reuse a single column conversion indiscriminately. Include non-BMP text
(such as emoji), multibyte text, and CRLF in our consumer-specific mapping tests.
This study did not execute a browser Unicode source-map test.

## Testing and runtime navigation

[Studio's resolver](../reference/roundhouse/wasm/studio/studio.js),
`rubyLocForResult`, takes the test map's first source file and searches its Ruby
text for a declaration matching the generated test name. It falls back to the
generated method's first mapped location. This is useful test navigation but not
exact failing-assertion mapping or runtime stepping. The documented limitation
is therefore supported by the implementation, not merely a roadmap statement.

For rustyruby: emit stable test IDs, declaration spans, and assertion spans
directly. Avoid reverse-engineering locations from lossy test names. Our
[test emitter](../lib/rustyruby/test_program.rb) already marks assertions and
embeds their source location in failure messages; build on that foundation.

Roundhouse's independent [response comparison oracle](../reference/roundhouse/docs/guide/verifying.md)
also matters: translated tests alone can agree with incorrectly translated code.
Use CRuby comparisons where compatible, and independent expected results or
native reference implementations for language extensions.

## Native mapping: useful precedent, different backend

[source_markers.rs](../reference/roundhouse/src/emit/ruby/source_markers.rs) emits
`#<SPINEL_SOURCE>path:line` before methods/statements; `finish` normalizes markers
to column zero and removes repeats, superseded markers, and trailing markers.
[project.rs](../reference/roundhouse/src/project.rs),
`spinel_files_with_source_markers`, wires this into packaged Spinel output.

The documented continuation is lowered Ruby to Spinel to C line directives and
native debug information. Markers pin the source location until the next marker;
there is no unpin form, so intervening generated code can inherit the previous
location. This is not evidence of a polished original-language variable inspector.

Searches of the Rust emitter, editor integration, and executable entry points
found no LLDB/DWARF/debug-adapter integration establishing original-Ruby native
breakpoints. We still need the proposed Rust debugger feasibility experiment.

## Practical next steps for rustyruby

These are recommendations for the implementation session, not changes made here.

1. Extend existing source mappings to explicit ranges and generated-code origin
   metadata. Do not require a whole compiler rewrite: evolve the current emission
   boundary first, retaining metadata as the representation becomes richer.
2. Persist generated Rust and a versioned build manifest/map together, with source
   hashes, generated paths, executable path, and debug profile. Check stale maps.
3. Reuse the mapping for structured diagnostics and test results. Existing
   `Commands.report_diagnostic` translates a primary generated Rust error line
   and then prints the Rust diagnostic; secondary spans and source-level ranges
   remain opportunities. Preserve unmappable native diagnostics honestly.
4. Prove one source breakpoint in a synchronous multi-file executable through
   LLDB. Then add helper stepping and readable locals, and debug one native test.
   A forward map for diagnostics also needs an inverse lookup for breakpoints;
   one source expression can correspond to several executable locations.
5. Add editor query support over the source-oriented analysis. Test a web handler
   after the synchronous debugger proof. Async tasks, expression evaluation, and
   optimized builds remain separate work, not implied by line mapping.

Completion evidence should include source breakpoint resolution, local-variable
inspection, step-over/step-in behavior, assertion navigation, and stale-source
detection. A map file existing is not sufficient evidence.

## Verification performed and limits

- Inspected source registration, span inheritance, ERB translation, TypeScript
  printer/serializer, LSP/query separation, Spinel marker wiring, Studio test
  navigation, and relevant checked-in unit tests.
- Executed seven assertions against the actual dependency-free
  `wasm/lib/sourcemap.mjs` consumer using a hand-authored map: same-line column
  selection, cross-file cumulative mappings, unmapped/out-of-range lines,
  return to an earlier original position, and path normalization. All passed.
- No built Roundhouse executable was present at the checked local debug/release
  paths. Did not build the compiler, run the browser suite, launch Spinel, or
  validate native debugging. Source tests inspected are not reported as executed.
- No Roundhouse source or rustyruby compiler code was changed by this study.
