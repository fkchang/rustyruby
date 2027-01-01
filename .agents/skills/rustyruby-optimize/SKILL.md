---
name: rustyruby-optimize
description: Audit Ruby compiled by RustyRuby, benchmark and optimize hot paths, or revisit a saved baseline after a compiler change. Use for generated Rust performance, allocation and ownership costs, and release regressions.
---

# Optimize Ruby for RustyRuby

Find the Ruby entry point, its actual compiler and the command the user runs.
Read the build script. Separate compiled Ruby from CRuby orchestration,
handwritten Rust, native bindings and subprocess startup. Choose a measurable
operation and check which layer owns its cost.

For a supported entry, use `rustyrb map --focus METHOD --effects ENTRY.rb`
to find direct callers and outside dependencies. Unobserved calls can be
absent. The map provides no allocation count. Measure the actual hot path.
Keep compiler latency, native runtime and agent usage separate in reports.
See `docs/agent-development.md` for examples.

For standalone native tests, `rustyrb test --max-allocs N TEST.rb`
counts allocations and reallocations across each example. To exclude setup,
use a top-level `assert_allocations(N) { ... }` in the example instead.
Keep budgets deterministic, check the result inside the block, and verify
a deliberate copy exceeds the budget. Counts are process-wide, not bytes.
When a budget fails, inspect `rustyrb emit --test TEST.rb` for copies in
the measured helper before trying alternatives. Recheck the budget and
behavior after the edit.
For line filters, compare with `rustyrb parity --input rows.txt app.rb`
before timing. See `docs/developer-tools.md`.

## Choose the mode

- **Audit** when asked for opportunities. Use temporary builds and report
  ranked findings with evidence. Keep reports temporary unless asked to save
  a baseline. Leave application sources unchanged.
- **Optimize** when asked to make improvements. Capture the baseline first.
  Test one hypothesis at a time. Keep the simplest verified improvement.
- **Revisit** after changes to the compiler or app. Find the original receipt
  and replay command. Compare the same Ruby source and workload across
  compilers before attributing gains to a compiler. Recheck old workarounds.

## Measure the same work

Use the app's pinned toolchain. In the compiler checkout use `bin/rustyrb`.
Start with `rustyrb --version` and `rustyrb doctor`. Use synthetic or approved
fixtures. Avoid live actions, private transcripts and production writes.

1. Record the observable contract. Run the original Ruby under CRuby when
   compatible. For compiler-only DSLs use fixtures with independent expected
   results. Include empty input, misses, Unicode and relevant failure cases.
   Compare stdout, stderr, exit status, ordering and side effects. For streaming
   programs check when results arrive as well as their final bytes.
2. Run `rustyrb emit --pretty app.rb` and `rustyrb explain app.rb:LINE`.
   Trace allocations inside loops and distinguish copying a string from
   cloning a shared handle. Counts in generated source are clues, not
   allocation measurements. Never edit generated Rust as the shipped fix.
3. Build each variant once with `rustyrb build --release app.rb --out PATH`
   in a fresh temporary directory or use the app's release build. Warm up,
   alternate run order and keep individual samples. Time the actual call
   boundary separately from batched throughput. Compare medians and spread.
   Report small deltas as inconclusive when they overlap normal variation.
4. Look for repeated scans, unnecessary intermediate collections and work
   after a decisive result. Preserve mutation, aliases, evaluation order,
   overflow checks and Unicode behavior. Use inline RBS to resolve ambiguity.
   Verify that annotations change emitted code before crediting a speedup.
   Follow the compiler guide's concurrency review for I/O and callbacks.
5. Separate application changes from general compiler opportunities. For the
   latter retain a minimal Ruby reproducer and the relevant emitted Rust.
   Run the affected application tests before recommending adoption.

## Keep a replayable baseline

Save a fresh report beside the app's existing performance studies. Include
source and compiler revisions plus hashes for uncommitted variants, platform,
toolchain, flags, fixture generator or seed and input hashes, parity oracle,
raw samples with units, summary and reproduction command. Keep the original
receipt intact. Record peak memory or allocation data when relevant and
available. State what was not measured.

On revisit, rebuild the frozen original and current application with the same
compiler. Compare historical and new measurements only for matching source,
fixtures and environment. Report changed inputs or toolchains separately.
Distinguish single-call latency, throughput and whole-app impact. A useful
outcome can be keeping the existing Ruby.

In a RustyRuby source checkout the worked example is under
`examples/chat_canvas/scale/matcher/`. Follow its README to check Red Leader's
Jump and History matcher without launching the desktop.
