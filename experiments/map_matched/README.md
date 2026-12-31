# Does giving an agent the compiler's method map help?

A local paired experiment on the compiler at `e0a6c5d`. See [results by task](results.md)
and [the recorded responses and usage](results.jsonl). The runner uses real
Codex requests. The grader and report can run offline.

## Findings

On December 30, 2026 the mapped sessions finished faster in 17 of 20
pairs. Their total time was 125.693 seconds versus 150.104, down 16.3%.
Total tokens fell 19.8%, while uncached input plus output rose 16.4%.
This does not establish lower cost. Neither total reduction reached the
proposed 25% target. Median paired token change was -31.2%, a different
measure that gives each task equal weight.

The mapped agent made one fewer shell call in 12 pairs. Those pairs
accounted for 22.005 of the 24.411 seconds saved. In the other eight pairs
it used the same number of shell calls and more total tokens every time.
The best next test is a small file and method index on multi-file changes,
with detailed signatures and edges fetched on demand.

Both arms answered all eight navigation questions correctly. Mapped edits
passed 12/12 and plain edits passed 10/12 with strict patch application.
Two plain responses explain the entire difference.

* E4 targeted `crew_member.rb` instead of `policy.rb`. No threshold changed.
* E11 replaced `days * 8.0` everywhere, which also matched the suffix of
  `@holidays * 8.0`. The second replacement then had no target. Ignoring
  that redundant operation produced exactly the intended final files.
  Under final-state grading the overall score is 19/20 plain versus 20/20
  mapped. One wrong file is too little evidence for a general accuracy gain.

## Design

We fixed [20 tasks and their answer keys](cases.rb) before the first run.
Each task gets two fresh, read-only Codex CLI sessions in separate temporary
folders containing copies of the same source. One gets the task, the other
also gets the full text output of `rustyrb map main.rb` in its initial
prompt. This tests **automatic inclusion**. Agents do not have to discover
or invoke a new command. The hidden keys, grading script and compiler are
outside the fixture. The read-only setting prevents edits. Fixture-only
reads are requested in the prompt, not enforced by a filesystem jail.

* Codex CLI 0.179.0, GPT-6.2-Sol, low reasoning, ephemeral sessions, no
  agents within a session, no apps, plugins or memories. See the exact
  [flags and prompt](run.rb). Same 90-second agent timeout for both arms.
  No hard token limit. Each task runs serially, plain first for odd IDs
  and map first for even IDs. Each group has equal numbers in each order.
* Eight navigation tasks ask for exact direct or transitive method sets.
  Twelve edit tasks ask for small literal replacements in JSON. A replacement
  is applied to every occurrence within the named file. Agents can inspect
  the code but cannot run tests or revise their answer after grading.
* Source comes from the [Red Leader matcher](../../examples/chat_canvas/hosted/match.rb),
  [score report](../../examples/score_report), [team capacity](../../examples/team_strength_percentage)
  and a [crew roster](../../examples/ratcn_roster/app.rb) policy extract
  with synthetic input. The rate plans are synthetic, with duplicate
  method names, an unused class and multiple files. The score folder includes
  other entry points. Only dependencies of `main.rb` count.
* The [grader](grade.rb) compares exact sets for navigation. For edits it
  requires each target to exist when applied and accepts any valid replacement sequence producing the exact intended source
  tree, including unchanged unrelated files. Formatting and literal types
  are part of the request. A semantically equivalent rewrite can fail.
  Only known answer keys are executed. For each of the 12 keys we check
  that a held-out batch changes the original CRuby output and that the
  modified program agrees under CRuby and RustyRuby. Both sessions can use
  the same verified output because passing edits are byte-identical.
* Wall time uses a monotonic clock from prompt preparation through CLI exit.
  It includes generating the map, local startup, model latency and shell
  calls. Fixture setup, validation builds and grading are outside the timer.
  Shell counts measure completed command events, not files or individual
  commands inside a pipeline.
* Tokens are CLI turn totals, input plus output across model calls. Cached
  input is a subset of input. The uncached column subtracts cached input
  from that total and retains all output. Reasoning tokens are already in
  output. These are usage counts, not a price or a measure of user-visible
  prompt size. The runner's large common instructions recur on tool calls.
* Change is the ratio of paired group totals minus one. Negative means
  less usage or time. The median takes the percent change within each pair
  before aggregating. If a plain count is zero it is excluded from that
  measure's median. Intervals resample whole pairs within each task type
  10,000 times with seed 4512. These are descriptive sensitivity checks.
  Related tasks share programs. There is only one run per task per arm,
  so the intervals do not capture repeated-run variance or model updates.

## Replay

Use Ruby 3.4.10, Rust 1.92.0 and the repository at this experiment's
revision. From the checkout root, the following commands use no model calls.

```sh
export LC_ALL=en_US.UTF-8 CARGO_BUILD_JOBS=2
cd experiments/map_matched
ruby grade.rb
ruby report.rb results.jsonl
```

The following command uses an authenticated Codex CLI and consumes usage.
Use a fresh file for a new run. The runner resumes complete rows when
given an existing file. Keep the original receipt unchanged.

```sh
ruby run.rb replay.jsonl
ruby report.rb replay.jsonl
```

This is a small, intentionally constrained study of source navigation and
edit proposals. It cannot establish a speedup for full feature development,
debugging, a different model, or a workflow where agents choose when to
fetch a map. No task requires compiling or testing by the agent. Larger
repository contexts and recurring compiler errors need a separate trial.
