# Did a compiler catalog and collection inference reduce failed builds?

[Per-task report](results.md) · [Session measurements](results.jsonl) ·
[Supported calls](../../docs/differences-from-ruby.md#look-up-a-method)

## Findings

On these six tasks the original compiler had five failed application builds
in three sessions. All six sessions on the new compiler passed their first
build. All 12 final programs passed both the withheld behavior checks and
the complete uncached native regression suite.

Total session time fell from 136.335 to 120.840 seconds (11.4%). Total tokens
fell 22.1%. **Uncached input plus output rose 24.6%**, from 29,837 to 37,164.
The rate-plan pair alone added 5,577 uncached tokens despite nearly equal
total usage (60,562 vs 60,322) and no catalog notes. Cached input on that
pair fell from 55,089 to 49,272. The run does not establish lower model cost.

Three tasks received catalog notes based on failures in the previous pilot.
In that subset, time fell 23.0% and uncached usage fell 7.5%. The score
agent used an empty string-name array with `include?`, the search agent
used `tr` and `delete_prefix`, and the method index used an empty caller
array. Old score attempts failed on hash lookup, array last and field access.
The old search attempted a two-argument slice, and the old index failed
on `include?`. The new sessions saw no compile failures, so this run cannot
measure the value of the revised error text in isolation.

After timing, a separate alias test caught a generated Rust borrow that
ended too early when two names shared an empty array. The follow-up patch
keeps that borrow alive for the membership check, improves diagnostics
for ambiguous iteration, missing record values and standalone slices, and
keeps the nil check for arrays of optional records. The measurements still
refer to the original timed revisions.

## Method

The [launcher](run.rb) pairs baseline `fad7e03` and treatment `51c8036` on
the [six existing change requests](../map_build/tasks.rb), alternating
which compiler runs first. We used GPT-6.2-Sol at low reasoning, Codex CLI
0.179.0, Ruby 3.4.10, rustc 1.92.0 and Apple Silicon macOS. Each session
starts from a fresh directory. At most two unrelated tasks run concurrently,
each with one build job and a 180 second agent timeout.

Both arms use the same [cached regression runner](../effect_cache/run.rb),
the same 15 baseline tests, a private warmed cache, a focused method map,
and a CLI check of CRuby and compiled output. The [treatment](trial.rb)
adds short method signatures and limits from the catalog for the scores,
match and index requests only. Selection is based on known prior problems.
This tests a combined intervention with targeted notes, not autonomous
discovery of the command. One pair per application cannot separate compiler
effects from model variability, prefix caching or machine load.

We count application failures from `compile failed: rustyrb:` diagnostics
in completed check commands. Session seconds start after cache priming and
include map preparation, model latency, edits, checks and repairs. Priming
and independent grading are excluded. Tokens come from turn usage. The
[grader](grade.rb) runs public and held-out cases in fresh directories and
runs all 15 regressions again without using a test cache. Each arm uses its
own compiler for grading.

## Replay

From this directory, regenerate the report without model calls. The second
command runs seven reduced collection failures derived from prior agent
attempts against CRuby. It includes both insertion styles for the index.
All seven failed with the old compiler and passed with the new one.

```sh
ruby report.rb results.jsonl
ruby replay.rb
```

To run a fresh experiment, point `baseline` at a separate clean checkout
of `fad7e03`. Use an authenticated Codex CLI. This consumes model usage.
Keep the private workspace logs local and review the edits before grading.

```sh
export LC_ALL=en_US.UTF-8 CARGO_BUILD_JOBS=1
work=$(mktemp -d)
ruby run.rb "$baseline" "$work"
# Inspect the edited Ruby applications in "$work".
ruby grade.rb "$baseline" "$work" > "$work/results.jsonl"
ruby report.rb "$work/results.jsonl"
```
