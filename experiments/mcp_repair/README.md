# CLI, MCP and automatic compiler repair

[Session totals and pairs](results.md) · [Numeric receipts](results.jsonl) ·
[Using the tools](../../docs/compiler-guide.md#repair-a-program-before-running-tests)

## Decision

Prefer the existing check workflow. Offer `rustyrb repair --help` when a
compiler rejection matches a known idiom. Use MCP where a client needs
a persistent, structured connection. The data does not support forcing
a repair call on every edit.

Across nine tasks the CLI used 59 completed model responses, 209.600 s
and 49,373 uncached tokens. MCP used 67 responses, 216.320 s and 55,327
uncached tokens. CLI used fewer responses on five tasks, tied three times
and used more once. CLI was quicker on six tasks and used fewer uncached
tokens on six. All nine CLI agents consulted `--help`. All nine MCP
agents invoked repair. The overall time difference is small for one
trial per workflow per task.

The baseline used 57 responses, 205.864 s and 46,360 uncached tokens.
The later integrated variant used 59, 225.892 s and 52,707 uncached tokens.
All 36 final implementations passed the public checks, clean held-out replay
and uncached regressions. These session totals include the consequences of different implementation
choices. Neither calling a repair tool nor automatically invoking it
demonstrated end-to-end savings over ordinary checks here.

The six unmodified requests showed a larger CLI advantage over MCP than
the three compatibility probes. In the seeded search session the MCP
agent made six catalog queries as well as a repair call. Tool calls can
share a model response. Across the CLI and MCP probes the loop repaired
the local-array cases and declined the instance-field case. The measured
compiler is `101ec39`. A follow-up change adds compiler-confirmed instance
fields. On fresh copies the updated repair loop restored all six seeded
calls to their exact original bytes without a model. The timings exclude
that extension.

## Protocol

Each session used the same compiler checkout, focused compact map,
application request, native regression suite and fresh, warmed test cache.
We used [the same six application changes](../map_build/tasks.rb) as the
earlier pilots. We separately repeated three changes after replacing
selected `length` calls with the CRuby synonym `size`. The score report
uses a local array, search uses local arrays and the team application
uses an instance variable. These are deliberate compatibility probes,
not an estimate of real-world error prevalence. The initial map and
cache were prepared before injecting those edits.

| Workflow | What the agent was told |
| --- | --- |
| plain | Edit the app and run `./check`. This is the baseline without an automatic repair command. |
| cli | Also use the project-local `./rustyrb repair` in apply mode before checking. Help is available. |
| mcp | Also use the bound RustyRuby MCP repair tool in apply mode before checking. |
| integrated | Same instructions as plain. The local check script invokes the CLI repair loop internally before native verification. |

The first three workflows rotate order across tasks. Integrated is a
follow-up run after the original comparison. It is more exposed to
time-of-run and cache effects. Each workflow has one session per task.
At most two distinct applications run concurrently, each with a single
build job. All agents can inspect and edit their own fixture and use the
shell. Only the MCP arm has the RustyRuby server connected. It runs over
stdio with a fixed entry and temporary per-session settings. No user
configuration was changed. The CLI uses a wrapper for the same compiler
and Ruby installation. The prompts identify the tool but do not give the
full command or require a help lookup. An agent can combine shell steps.
MCP does not run arbitrary shell commands. Native checks run through the
same workspace script in all arms.

The [runner](run.rb) uses Codex CLI 0.179.0 with GPT-6.2-Sol at low
reasoning, fresh ephemeral sessions and a 180-second timeout. Agent time
includes CLI startup, MCP discovery where applicable, model latency,
shell commands, edits, repairs, application builds and native regressions.
It excludes fixture preparation, precomputed maps, priming and independent
verification. Times are summed across overlapping sessions.

## Counting

* A model call here means a completed model response. The runner counts
  the redacted copy of each `codex.sse_event` with `response.completed`,
  excluding the 2-input, 0-output transport warm-up. It checks that summed
  input, output and cached input tokens **each** match the CLI's final
  usage. It aborts on any mismatch. This excludes failed transport
  attempts. See [Codex telemetry](https://developers.openai.com/codex/agent-approvals-security).
  The stderr stream is filtered in memory. Raw telemetry is not saved.
* Shell commands and MCP calls are counted separately using completed tool
  events. They are not used to estimate model responses. A shell pipeline
  may contain more than one command. Help counts are shell events containing
  `--help`. Applied counts sessions where a tool reported writing a file.
  The `failures` receipt field counts application compile diagnostics from
  the visible checker only. A repair can stop earlier than that stage.
* Uncached is input minus cached input plus output. Fresh means input minus
  cached input. Total includes all input and output. These are CLI usage
  counts, not a price.
* The [independent grader](grade.rb) rebuilds each submitted application in
  a clean directory, checks the original public and held-out cases under
  CRuby and RustyRuby, then runs all 15 regressions uncached. A pass
  requires the agent's final visible check and both independent checks.
  It does not prove every possible behavior or code-quality requirement.

## Replay

The report can be regenerated locally without model calls.

```sh
cd experiments/mcp_repair
ruby report.rb results.jsonl
ruby verify_seeds.rb
```

A new experiment consumes model usage. The optional live smoke test
also consumes usage. Use an authenticated Codex CLI and a fresh private
directory. Run only trusted code. Review agent edits before grading.
Event logs and agent workspaces remain local.

```sh
export LC_ALL=en_US.UTF-8 CARGO_BUILD_JOBS=1 CARGO_NET_OFFLINE=true
ruby smoke.rb
work=$(mktemp -d)
ruby run.rb "$work"
ruby run.rb "$work" --follow-up
# Inspect the edited applications under "$work".
ruby grade.rb "$work" > "$work/results.jsonl"
ruby report.rb "$work/results.jsonl"
```
