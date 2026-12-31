# Does stabilizing the agent prompt reduce uncached tokens?

[Results by task and round](results.md) · [Session receipts](results.jsonl) ·
[Using the prompt command](../../docs/method-map.md#prepare-a-short-agent-prompt)

## Decision

All 36 implementations passed visible checks, fresh public and held-out
CRuby/native checks and the full uncached 15-example suite.

Keep `rustyrb context` opt-in. This run did not show a token or time
advantage over the previous prompt. The stable group used **6.1% more
uncached tokens** (86,480 vs 81,522), with lower usage in 8 of 18 pairs.
Total tokens rose 5.5% and summed session time rose 0.6%. The percentage
of input counted as cached was 93.99% for the previous prompt and 93.94%
for the stable one, a difference of about 0.05 percentage points.

Uncached usage changed by +20.5%, +4.0% and −5.6% in rounds 1–3.
Only the final round favored the new prompt. This is insufficient evidence
of a cache warm-up effect. The new prompt had two compile failures in
round one (unsupported bare `each_line` and a class-body declaration).
Neither group hit an empty-collection error. Both arms compiled on the
first attempt throughout rounds two and three.

The rate-plan task accounted for 5,878 additional uncached tokens despite
slightly lower total token usage. Neither arm received catalog notes there.
Across the whole study the stable group made 49 shell calls vs 44.
These differences make it hard to attribute the overall change to note
selection or prefix reuse. For a follow-up, hold the instructions and
working path constant while testing one change at a time.

## Protocol

We ran three rounds of the [six existing change requests](../map_build/tasks.rb).
Each round had one previous-prompt and one stable-prompt session per task.
The baseline uses the [previous treatment prompt](../catalog_feedback/trial.rb),
including manually assigned catalog topics. Both arms use the same
compiler, compact focused method map, public app check, isolated and warmed
15-example native test cache, and 180-second agent limit.

The experiment used the implementation on top of `ca98f3a` with identical
compiler code in both arms. The first 581 bytes of the treatment user
prompt are constant, including the verification workflow and newline.
The application request and map are outside that prefix.

The [new builder](../../lib/rustyruby/agent_context.rb) puts the common
instructions and the runner's verification workflow first. Entry, method,
request, source locations and selected catalog guidance follow. The runner
[uses a fixed working path](run.rb) for the stable arm so that the path
presented by the client also stays constant. The directory is moved away
after each session. A new directory is populated from the original sources
before the next session. No agent edits, native results or conversations
are reused between trials. Baseline workspaces retain their individual paths.

| Request | Previous notes | Automatically selected |
| --- | --- | --- |
| Score report | Hash lookup, array membership | Hash lookup |
| Search | Lowercasing, string indexing | Lowercasing, string indexing |
| Method index | Array membership | Array membership |
| Rates, crew, team | None | None |

Selection uses English operation cues and explicit detailed API names in
the request, with a maximum of two distinct notes. The selector receives
neither task IDs nor answers. These cues were developed with knowledge
of earlier failures on these tasks. The selector is not a general semantic
search engine. Only one of six tasks changes its set of methods. The
comparison measures the whole intervention, including the instruction
wording and path, and cannot isolate the contribution of each part.

Each session uses Codex CLI 0.179.0, GPT-6.2-Sol, low reasoning,
workspace writes and no delegation. Two unrelated applications run
concurrently, with one build job per session. Each wave contains one
session per condition. Task order rotates by two each round. Within a
task, condition order reverses in round two. Each condition goes first
nine times. The experiment runs all 18 pairs before drawing conclusions.

## Measures

* Uncached tokens are input minus cached input plus output. Fresh input
  excludes output. Total tokens are all input plus output, including
  reasoning already in output. The CLI reports aggregate usage for the
  entire turn. It does not expose which individual prompt bytes were reused.
  Cached tokens are not a billing estimate.
* Seconds measure elapsed time from preparing compiler context to agent
  exit. They include commands and repairs. We sum session time, so overlap
  counts twice. Cache priming and independent grading are excluded.
* Compile failures count application compile diagnostics from completed
  shell commands. Failed builds can be repaired within a session. A passing
  session requires the visible check and a clean [replay](grade.rb) of the
  public and held-out app cases under CRuby and native execution, plus all
  15 native regressions with caching disabled. Source hashes cover the
  sorted relative application filenames and contents.
* Repetitions help distinguish a consistent result from a single cache
  hit. The 18 pairs represent six tasks, not 18 independent applications.
  Provider routing, cache availability, model choices and machine load vary.

## Replay

From this directory, regenerate the tables without starting model sessions.

```sh
ruby report.rb results.jsonl
```

For another experiment use an authenticated Codex CLI, Ruby 3.4+ and Rust.
The runner makes 36 model calls at the session level, each potentially
spanning many requests. It creates local workspaces and private event logs.
Run in a new temporary directory and inspect the generated application
sources before executing them for grading.

```sh
export LC_ALL=en_US.UTF-8 CARGO_BUILD_JOBS=1 CARGO_NET_OFFLINE=true
work=$(mktemp -d)
ruby run.rb "$work"
# Inspect agent changes in each workspace.
ruby grade.rb "$work" > "$work/replay.jsonl"
ruby report.rb "$work/replay.jsonl"
```
