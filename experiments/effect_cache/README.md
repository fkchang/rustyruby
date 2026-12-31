# Does reusing pure test passes help an agent finish a change?

[Paired measurements](results.md) · [Session receipts](results.jsonl) ·
[How reuse works](../../docs/compiler-guide.md#reuse-individual-native-test-passes)

## Findings

The six cached sessions used 155.330 seconds and 38,758 uncached tokens,
compared with 142.390 seconds and 33,514 uncached tokens for full runs.
That is **9.1% more time and 15.6% more uncached tokens**. The initial
runs excluded from the timers totaled 12.708 seconds for cached sessions
and 13.225 for full sessions. All 12 agents reached a passing public check.

The cached group encountered seven application compile failures and the
full group encountered four. All eleven errors occurred before native
regression testing. For example, the cached score task alone took 14.455
seconds longer than its counterpart, exceeding the aggregate difference.
The samples cannot isolate how much of the variation comes from the agent
rather than the test command. A useful next target for the compiler is
the repeated rejection of calls to `include?` on empty arrays with no
inferred element type.

On identical code the native regression command was faster on all 12
replays. The total fell from 24.558 to 11.880 seconds, a **51.6% reduction**.
It reused 103 of 180 individual examples. All 12 implementations passed
held-out checks and both regression modes. This demonstrates faster test
runs on this workload. It does not demonstrate faster end-to-end agent work.

## Protocol

We repeated the [six build-and-repair requests](../map_build/tasks.rb)
using compiler revision `eb60dee`. Each task has two fresh GPT-6.2-Sol
sessions using Codex CLI 0.179.0, low reasoning, the same focused compact
map, and a 180-second agent timeout. One condition uses `rustyrb test`
and the other uses `rustyrb test --cached`. Both get an initial run of
the original suite outside the agent timer, measured as `prime_s`.
Each workspace gets its own cache. There are at most two concurrent
sessions on distinct tasks with one build job each. Half the tasks start
with each condition.

The original study's visible check had no native regression suite. It
compiled the application and checked input/output. We kept that check
and added the same [15 native regression examples](suite.rb) across six
test files to both arms. Only when the application check passes does
the regression command run. The search helpers were moved into a separate
source file so the tests can require them without running the CLI.
The app and test paths are inside one workspace. Agents are prompted
to edit only the application and run the root checker. The timings are
comparable within this experiment, not directly to the earlier pilot.

The runner used compiler checkout `eb60dee` and Codex CLI 0.179.0.
The suite includes two class-based entries that always execute. Ten of
the original 15 cases can be reused before an edit. There is no manual
changed-file list. The runner reports native test descriptions for cases
it executed, plus a count of reused passes. Token totals include model
instructions and all calls in the session. Fresh input is input minus
cached input. Uncached combines fresh input and output, as in the earlier
pilot. These are usage counts, not a price. Session seconds include
context generation, model latency, edits and test attempts. They are
summed even when sessions overlap.

## Independent verification

For every final implementation the [grader](grade.rb) rebuilds the app
in a clean directory and reruns the earlier public and hidden cases under
both CRuby and RustyRuby. It also prepares a clean copy of the original
six programs, primes its native suite, overlays just the agent's changed
application and times both the full and cached regression command on
that same source. Replay order alternates within each pair. Replays
exclude priming and model calls. The grader checks success and the
15-example summary and records the reuse count. Both runs must agree
on the unchanged regression expectations.

This separates the test command's cost from differences in agent choices.
There is one run per task per condition. Cache hits, model behavior, machine
load, the number of repairs and changing source all affect these totals.
No assumption of general speedup or token savings follows from six pairs.

## Replay

Ruby 3.4.10, Rust 1.92.0 and Apple Silicon macOS were used. From this
directory regenerate the report without model calls.

```sh
ruby report.rb results.jsonl
```

A fresh experiment consumes Codex usage. Choose a new private directory
outside the checkout. Keep the local prompts, event logs and source edits
private. Review the edited applications before grading them.

```sh
export LC_ALL=en_US.UTF-8 CARGO_BUILD_JOBS=1
work=$(mktemp -d)
ruby run.rb "$work"
# Inspect the final source files in each task directory.
ruby grade.rb "$work" > "$work/replay.jsonl"
ruby report.rb "$work/replay.jsonl"
```
