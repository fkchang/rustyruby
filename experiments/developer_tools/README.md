# Do the four developer tools help agents finish real changes?

[Paired results](results.md) · [Session counts](results.jsonl) ·
[CLI guide](../../docs/developer-tools.md)

## What we learned

Both application workflows passed all 18 submissions, including fresh
hidden checks and 15 uncached native examples each. Reactive verification
reduced visible build failures from 16 to 3. One original search session
contributed seven. Excluding that pair leaves 9 versus 2. Five behavior
checks failed during candidate edits versus none in the control.
Seven candidate sessions applied repairs. Uncached usage rose in both
rounds (+8.4% and +2.4%). Overall the candidate used 2.7% more model
responses, 2.0% more time and 5.3% more uncached tokens.

The source exercise tied on accuracy. Search took fewer commands.
Both budget groups reached the same zero-allocation implementation.
The candidate agents tried several edits after seeing a failed budget.
The optimization guide now suggests inspecting generated Rust first.
That follow-up and the explicit executable-path handling in the parity
runner came after the timed trials. Neither change was timed.

**A scoring caveat.** Both controls returned `[9223372036854775808]`.
The prompt requested a minimal difference without specifying integer
range or requiring successful exits. CRuby prints the number, while
native `String#to_i` rejects it outside the signed 64-bit range. Both
candidate runs returned `[0,0]`, exposing the intended duplicate bug.
Under the output-only rule the targeted score is 4/6 versus 6/6.
Counting any divergence gives both groups 6/6. A repeat should specify
the domain and failure category in both prompts.

## Two different questions

**Application changes.** We repeated the [six development requests and
three compatibility probes](../mcp_repair/README.md) twice on each of two
revisions. Each pair has the same application, focus, public cases, shell
permissions and 15 native regression tests. The control uses `355b389`
and the ordinary `build` step. The candidate uses `b989b56` and
`verify --repair` in place of that build. Both use an isolated warmed
test cache, the CLI wrapper and their own bundled application skill.
Agents receive the same check instruction and do not need to invoke
the repair tool separately. Timing includes edits, commands and repairs.
Preparation, the initial native suite and independent grading are excluded.

The compatibility cases change calls from `length` to `size` in the score,
search and team applications after preparing the map. A seeded problem
might disappear during an ordinary edit. Applied means the checker actually
reported a write. Compile failures count application build failures returned
by the checker, not internal rejections that the repair loop resolved.
A passing application requires a successful visible check, fresh CRuby and
native public and withheld cases, and a fresh uncached native suite.
The [grader](grade.rb) uses the original application builds without
automatic repair for final verification.

**Targeted exercises.** Three smaller matched tasks explicitly exercise the
other tools. Each runs twice per arm. The candidate prompt names the
applicable command. Controls get the closest previous workflow. The task
and scoring rules are in [exercises.rb](exercises.rb) and [grade.rb](grade.rb).

| Task | Control | Candidate | Independent success criterion |
| --- | --- | --- | --- |
| Find compiler callers | Local source search | `map --source` | Exact six manually checked method IDs, using a fixed copy of the main branch's compiler in both arms |
| Reduce a duplicate-handling error | Build and compare against Ruby | `parity --oracle` | Two equal signed integers. A fresh native run must disagree with Ruby and both shorter controls must match. |
| Avoid a copied value | Behavior spec and emitted Rust | Native scoped allocation assertion | A clean budget check on original and changed keys and values, using the candidate meter in both arms |

The targeted tasks use explicit hints and different test feedback. Their
results measure those workflows, not unaided feature discovery. They are
reported separately from the application sessions. The experiments are
small, use overlapping programs, and do not establish a general speedup.

## Accounting

Codex CLI 0.179.0, GPT-6.2-Sol, low reasoning, 180 seconds per fresh session.
The runner uses two different tasks concurrently at most and one build
job per session. It varies task order and reverses condition order between
rounds. The CLI reports input, cached input and output. The runner counts
completed model responses from the redacted telemetry events and requires
their token sums to match the complete turn. Shell commands are a separate
measure. Uncached usage is input minus cached input plus all output.
Totals sum session seconds even when they overlap. They are neither a price
nor wall time to run the entire study.

## Replay

From this directory, regenerate tables without running agents.

```sh
ruby report.rb results.jsonl
# Separately reproduce the local compiler checks in local.json.
ruby local.rb
```

A fresh run requires separate compiler checkouts, a signed-in Codex CLI
and model usage for 48 sessions. Use a clean reference at `355b389` and
the candidate compiler at `b989b56` with this experiment directory copied
into it. For a current-workflow repeat use the present checkout instead. Use a fresh directory
outside either checkout. Keep local event logs, responses and temporary
project copies private. Review submissions before running them for grading.

```sh
export CARGO_BUILD_JOBS=1 CARGO_NET_OFFLINE=true LC_ALL=en_US.UTF-8
work=$(mktemp -d)
ruby run.rb "$baseline" "$work"
ruby exercises.rb "$baseline" "$work"
# Review the generated application changes.
ruby grade.rb "$baseline" "$work" > "$work/replay.jsonl"
ruby report.rb "$work/replay.jsonl"
```
