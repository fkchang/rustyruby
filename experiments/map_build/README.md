# Can a smaller method map help agents ship a working change?

This follows the [read-only pilot](../map_matched/README.md). Here every
agent got its own writable source tree and ran a compiler and tests. See
[per-run measurements](results.md), [machine-readable receipts](results.jsonl)
and the [map options](../../docs/method-map.md).

## What happened

On December 30, 2026, all 24 sessions passed the independent rebuild and
held-out checks. Three of six programs in every condition passed the first
visible check. Scores, search and the method index needed repairs. There
were five failed compile attempts without context, three with full context,
and four each with compact and focused context. No correctness advantage
was observed. The narrow test cases leave room for untested defects.

Against plain, focus used 27.6% less uncached input, 25.2% less uncached
input plus output and 18.8% fewer total tokens. It took 8.2% less time.
Fresh input was lower on all six tasks, but the difference was only 12
tokens for scores and 23 for the index. Against full, focus used 26.4%
less uncached input plus output and took 2.6% longer. Compact and full
were within 0.2 seconds of one another over six tasks.

The prompt additions totaled 5,246 bytes for full, 1,307 for compact and
788 for focus. Focus also saved five command calls against plain. The
observed token difference includes retries and changing cache hits. It
cannot be attributed entirely to shorter map text. The 25% reduction
applies to one token measure, not total tokens or elapsed time.

Use compact to locate an unfamiliar method, then focus when its ID is
known. The results support trying that workflow. They do not establish a
universal default or a reduction in billing.

## Using the tool on itself

The [focused agent's index](index/main.rb) is preserved unchanged with
[its formatter](index/display.rb). From this directory run

```sh
ruby ../../bin/rustyrb map --compact --focus display_row index/main.rb
ruby self_map.rb
```

The [self-check](self_map.rb) gets the program's own JSON map, converts the
four relevant fields to TSV, then passes those rows to the compiled program.
With a minimum of one distinct caller other than top-level code it returned

```text
display_row display.rb:7 1
source_location display.rb:3 1
```

This exercises a RustyRuby tool on its own dependency graph. The host CLI
uses CRuby libraries outside the supported subset, including Pathname.
It cannot yet be mapped as a RustyRuby application.

## Design

Six change requests, each run in four fresh Codex CLI sessions. All sessions
for a task received the same entry point, relevant method name, requirement,
source and public tests. The [runner](run.rb) varied the initial context.

| Condition | Initial compiler output |
| --- | --- |
| plain | None |
| full | `map main.rb` |
| compact | `map --compact main.rb` |
| focus | `map --compact --focus METHOD main.rb` |

The experiment measures automatically supplying context. It assumes that a
method of interest is known. It does not test discovering the command, choosing
a focus autonomously or requesting a second map after an edit. All views
use the compiler's resolution. Smaller views still lower the whole entry.

The [tasks and test inputs](tasks.rb) were fixed before the run.

| Program | Change | Held-out checks include |
| --- | --- | --- |
| Rate plans | Shared capped credit across routes and one plan exception | Negative inputs, credit boundaries, unaffected route |
| Scores | Normalize, deduplicate by maximum and introduce a new band | Bad input, case sensitivity, boundary values |
| Red Leader search | Ignore ASCII case, deduplicate terms, literal exclusions | Fuzzy vs literal negatives, lone hyphen, tags |
| Crew roster | Weighted overtime and a new warning | Thresholds, inactive row, assignment status |
| Team capacity | Limit time off per known member and recompute totals | Fractional leave, no members, excess holidays |
| Method index | Filter a caller report by directory and fan-in | Nested directories, similar prefixes, duplicates, entry calls |

The first five reuse [the original fixture builder](../map_matched/cases.rb).
Rate plans are synthetic. Crew uses an extracted policy with a small driver.
The last task uses real compiler JSON from the team example, flattened into
tab-separated rows plus two synthetic edge cases. The program being changed
is itself a RustyRuby consumer of compiler metadata.

## Measurement

Codex CLI 0.179.0, GPT-6.2-Sol with low reasoning, 180 seconds per session,
Apple Silicon macOS, Ruby 3.4.10, Rust 1.92.0. Two distinct applications ran
at a time, with a single build job per session. The four conditions rotated
in a fixed order across tasks. The workspace allowed edits and disabled
network access for agent shell commands. The harness did not expose the
held-out cases in the task directory. Agents could inspect the visible
checker and inputs. Model calls, cache hits and machine load are variable.

* Session time starts before generating context and ends at CLI exit. It
  includes agent compilation, testing, and repairs. Totals sum session
  seconds even when runs overlapped. Setup and independent grading are
  excluded. Bytes count the added prompt text including the command label.
* Total tokens are input plus output. Fresh input subtracts cached input.
  Uncached combines fresh input and output to match the previous pilot.
  Reasoning tokens already count toward output. Counts are not a bill.
* Each visible check builds the current program, then checks CRuby and
  native output and diagnostics against fixed expectations. A failed
  compile stops that attempt. The agent can change its files and try again.
  The [grader](grade.rb) copies application source into another directory,
  builds again, and requires both public and held-out cases to pass.
  Source hashes cover each relative filename and contents in sorted order.
* A single run per condition on six small applications is a pilot. The tasks
  are larger than literal edits but still scoped. Caching and compiler
  retries can dominate. A pass means the tested behavior worked, not that
  every edge case, internal design request or application workflow was verified.

## Reproduce

From this directory, regenerate the tables from recorded usage without
calling a model or compiling anything.

```sh
ruby report.rb results.jsonl
```

For a fresh run, use a compatible Ruby and Rust environment with the signed-in
Codex CLI. This consumes model usage. Choose a fresh directory outside the
checkout. The directory holds private local logs and agent edits. Inspect
the edits before executing them for grading. Do not publish raw session logs.

```sh
export LC_ALL=en_US.UTF-8 CARGO_BUILD_JOBS=1
work=$(mktemp -d)
ruby run.rb "$work"
# Inspect the application edits in "$work" before grading.
ruby grade.rb "$work" > "$work/replay.jsonl"
ruby report.rb "$work/replay.jsonl"
```
