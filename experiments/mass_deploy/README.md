# Mass-deploy TUI

**Question:** Can Ruby deployment policy, replay data, and installed native
packages support a terminal app while preserving the original runner's live
boundary? **Status:** Production-validated pilot with offline verifier coverage;
live use requires the separate original repository. **Reproduce:** Use the installed-gem
build and fake-runner checks below. **Limits:** No test here authorizes a real
deployment; live actions depend on the original tool and its credentials.

**Production case study:** [December 23, 2026 — authentication failure and successful retry](production-case-study-2026-12-23.md), including two redacted real-deployment replay recordings.

`tui.rb` is a compiled Ruby application with two offline modes and one explicit live mode:

- `--test` shows the original seeded choice: admin and billing-engine are deployable; labs is reported as deployed separately. Confirm with `y`, cancel with `n`, and quit with `q` or Ctrl+C. The fixed test durations are 2 seconds for admin and 3 seconds for billing-engine. Admin starts alone; the remaining services start together after it completes. The table shows measured elapsed time to two decimal places.
- `--replay FILE` reads one v1 JSONL recording as a single global timeline. It accepts a header containing several services and preserves event order at equal timestamps. It does not reschedule one recording per service or run a subprocess. A missing exit, malformed event, nonzero exit, or zero exit without every service's completion marker fails visibly.
- `--live ORIGINAL_REPO` through the shipped `launch` script starts read-only candidate discovery, displays the canonical selected systems and notes, then waits for `y`. Only `y` after the selection is visible launches one original `bin/mass-deploy` process with the whole selected list. The original runner owns admin-first scheduling and concurrent remaining services. `n` or `q` before confirmation launches no runner. During an active runner, `q` is disabled; Ctrl+C deliberately interrupts its process group and reports failure. Interruption cannot roll back external operations already submitted.

There is no default live fallback. The offline modes do not contact Jira, deploy, record, or invoke speech. Live mode uses `live_bridge.rb` with the original repository's Ruby runtime, `bin/deploy_string`, canonical `lib/system_list.rb`, and `bin/mass-deploy`. The runner may invoke speech; the compiled UI does not duplicate it. The original `app.rb`, `workflow.rb`, `deployments.rb`, and `replay_runner` remain historical examples and are not loaded by this app.

### Before a real deployment

From the original `rancher-deploy-tool` checkout, select its Ruby runtime
(currently Ruby 3.2.4), verify `bundle check`, and ensure the normal deploy
credentials and `JIRA_TOKEN` are available. Then set `RUSTYRUBY_CHECKOUT` to the absolute path of this checkout and run the packaged launcher:

```sh
export RUSTYRUBY_CHECKOUT=/absolute/path/to/rustyruby
"$RUSTYRUBY_CHECKOUT/target/mass-deploy" --live "$PWD"
```

Review the Jira-derived list before pressing `y`. Use `n` and then `q` to
cancel before any deployment starts. Keep the original `bin/mass-deploy-sw`
available as a fallback **only before confirming**; do not start it if the
new UI has already launched a runner until the actual deployment state has
been checked.

Live recording defaults to the original tool's `lib/deploy_recorder.rb` and
its timestamped `log/mass-deploy/*.jsonl` files. The bridge writes only after
confirmation, tees the merged runner output, preserves the exit status, and
prints the actual filename. Recording failures warn and do not retry the
deployment. Set `MASS_DEPLOY_RECORD=0` to opt out, or
`MASS_DEPLOY_RECORD_PATH=/absolute/path.jsonl` to choose a filename (the
recorder avoids overwriting existing files). Interrupted or abruptly killed
recordings may be incomplete and are not evidence that the deployment stopped.
Replay one afterward with `"$RUSTYRUBY_CHECKOUT/target/mass-deploy" --replay FILE`.

## Build from installed gems

Copy `Gemfile`, `Gemfile.lock`, `tui.rb`, `model.rb`, `replay.rb`, `live_tui.rb`, `live_discovery.rb`, `live_bridge.rb`, and `launch` into a disposable directory. Copy `admin-replay.jsonl` too if you want to run the replay command below. Install the `rustyruby`, `rustyruby-ratatui`, and `rustyruby-process-stream` gems there. From that directory:

```sh
bundle lock --local
CARGO_NET_OFFLINE=true rustyrb build tui.rb --out mass_deploy_tui
./mass_deploy_tui --test
./mass_deploy_tui --replay admin-replay.jsonl
./launch --live /absolute/path/to/original/rancher-deploy-tool
```

The launcher resolves its sibling `mass_deploy_tui` binary and `live_bridge.rb` so the three files can be moved together. The internal binary CLI is `--live ORIGINAL_REPO BRIDGE_PATH`; the launcher supplies that path for normal use. `target/mass-deploy` is the launcher in this checkout, with `target/mass_deploy_tui` and `target/live_bridge.rb` beside it. The compiled UI itself runs without Ruby, but live discovery and the original runner require Ruby, Bundler, the original repository, and its runtime credentials. `ruby` and `bundle` must resolve in `PATH` to the intended original runtime. The bridge removes inherited consumer `BUNDLE_GEMFILE` and `RUBYOPT` before discovery, then sets the original Gemfile for the one runner. It captures discovery debug output without showing raw Jira responses. The app has no `--plugin`, inline Rust, checkout binding path, or special compiler entry point. Cargo may need online access on the first build if pinned dependencies are not cached.

From `experiments/mass_deploy` in the source checkout, run the pure policy and validation tests under CRuby. The disposable production bundle does not include `test/`:

```sh
ruby test/model_test.rb
ruby test/live_discovery_test.rb
ruby test/live_bridge_test.rb
ruby test/production_recordings_test.rb
```

After compiling, run the PTY verifier from the repository root with `R2R_MASS_DEPLOY_BINARY=/absolute/path/to/mass_deploy_tui ruby experiments/mass_deploy/verify_mass_deploy_tui.rb`. Set `R2R_MASS_DEPLOY_FRAMES` to save text frames in a chosen directory. Rendering and terminal lifecycle are native only; `model.rb` and `replay.rb` are also ordinary CRuby code.

The live verifier runs only temporary fake original repositories: `R2R_MASS_DEPLOY_BINARY=/absolute/path/to/mass_deploy_tui R2R_MASS_DEPLOY_BRIDGE=/absolute/path/to/live_bridge.rb ruby experiments/mass_deploy/verify_mass_deploy_live.rb`. It checks confirmation guards, exact one runner invocation, streaming/failure status, terminal restoration, and process-group cleanup on a fake child. No original discovery or deployment command is run by this verifier.

Set `R2R_MASS_DEPLOY_RECORDER` to the original checkout's absolute
`lib/deploy_recorder.rb` path when running the live verifier and
`test/live_bridge_test.rb` to also exercise the actual recorder against the
isolated fake repositories. Without it, recorder-specific tests are skipped.

`ruby spec/verify_generic_extensions.rb` separately compares the non-deployment compiler operations under CRuby and native code. Set `R2R_GENERIC_CLI`, `R2R_GENERIC_RUBY`, `GEM_HOME`, and `GEM_PATH` to run it against an isolated installed compiler instead of the checkout CLI.

## Recorded compiler gaps

The first installed-gem Ruby probe was `JSON.parse(File.read(path).lines.fetch(0)).fetch("systems").is_a?(Array)`, which failed at `is_a?` with `unsupported call is_a?`; the following `.fetch(0).to_s` failed with `unsupported call to_s`. A model probe using `statuses.fetch(index)` failed with `array index must be a nonnegative integer literal`. `Process.clock_gettime(Process::CLOCK_MONOTONIC, :millisecond)` failed with `unsupported or undefined call clock_gettime`, and a marker probe using `line.start_with?("billing")` failed with `unsupported or undefined call start_with?`. Generic library operations now cover these forms. `spec/fixtures/programs/generic_extensions.rb` exercises them without deployment code; `examples/tutorials/table/direct.rb` exercises the reusable table widget.

For live mode, a boolean `attr_reader` used as a condition initially failed `expected boolean condition`; the generic referenced-boolean lowering is exercised by `spec/fixtures/programs/boolean_reader.rb`. `frame.area.width` initially failed `unknown native operation width`; the reusable Ratatui rectangle operation and non-deploy table tutorial now exercise it. The first full live build then found a moved native command builder local; using separate discovery and runner builder locals fixed the application code. No deployment-specific compiler entry was added.

The native monotonic clock starts at its first call, whereas CRuby reports the platform monotonic clock's own epoch. This app uses only differences between readings. JSON `.to_s` is currently supported for a validated JSON string and `.to_i` for a validated signed integer; other JSON scalar conversions are outside this compiler subset. Dynamic array `fetch` accepts nonnegative indices and checks bounds; negative Ruby indices are outside this subset.

## Write a deployment workflow in Ruby

Start with [workflow.rb](workflow.rb). The confirmation calls a normal Ruby method, `deploy_selected`. It discovers candidates through [deployments.rb](deployments.rb), waits for admin if selected, stops on its failure, then waits for up to four concurrent workers with `Parallel.map`. Change `first = "admin"` or the early return to edit the policy. The list of available services comes from the runner at startup.

From the repo root, run either form and type **y** followed by **Enter**:

```sh
ruby experiments/mass_deploy/workflow.rb
bin/rustyrb build experiments/mass_deploy/workflow.rb --out ./deploy-workflow
./deploy-workflow
```

CRuby uses the `parallel` gem and standard-library `open3`. rustyruby recognizes these imports and emits scoped Rust threads and subprocess calls. The default subprocess is a [Ruby replay executable](replay_runner), so the fixture walkthrough uses Ruby for that child process in both cases. Each worker prints its output when it finishes. Exit status 1 reports a failed batch.

The first optional argument selects a recording file or directory of single-service JSONL recordings. The second selects the runner executable. Its `systems PATH` command prints one selected service per line. Its `run PATH NAME` command runs one service and reports success or failure through its exit status. This boundary lets tests substitute a runner whose workers must overlap. For a recording of interleaved output from an entire mass deploy, use the separate terminal viewer below.

`ruby experiments/mass_deploy/verify_deploy_workflow.rb` compares CRuby and the compiled binary on the supplied admin recording, on worker overlap and failures, and after two application-only policy edits.

## Mass Deploy simulation

[The Ruby app](app.rb) declares a timed deployment plan, table, status labels and keys. From the repo root:

```sh
bin/rustyrb run --plugin ./experiments/mass_deploy/bindings/timed_batch.rb experiments/mass_deploy/app.rb -- --test
```

Press **y** to start, **n** to cancel at confirmation, and **q** to quit. Admin takes two seconds. Billing-engine and marketing then start together and finish three and four seconds later, respectively. The completed table stays on screen until you quit.

The original Rancher tool classifies the seeded card as `admin` and `billing-engine`, with `labs` deployed separately. The example adds `marketing` to exercise overlap. To run just the original pair, append `admin billing-engine` after `--test`. The simulation uses local monotonic time and a static plan. Running it requires no Jira, Rancher or credentials.

`ruby experiments/mass_deploy/verify_mass_deploy.rb` drives the native binary through a pseudo-terminal. It checks cancellation, ordered and overlapping starts, individual completion times, a Ruby duration edit, automatic progress, and terminal cleanup. For a manual walkthrough, set `RUSTYRUBY_MANUAL_CLOCK=1` and press **.** to advance one second.

**Source comparison.** Using `o200k_base`, excluding comment-only and blank lines, the Ruby example is 161 tokens. The original 236-line entry point is 1,725 tokens and also handles Jira, subprocess output, failures, and speech. The original timer/progress loop alone (lines 150–179) is 290 tokens, including speech notifications. The new plan declaration is 52. The [Ruby binding](bindings/timed_batch.rb) and [Rust runtime](bindings/_timed_batch.rs) together cost roughly 3,400 tokens. They implement the scheduling and UI behavior that the application omits. These counts describe the initial timer-only implementation.

### Replay the admin session

```sh
bin/rustyrb run --plugin ./experiments/mass_deploy/bindings/timed_batch.rb experiments/mass_deploy/app.rb -- --replay experiments/mass_deploy/admin-replay.jsonl
```

Press **y** to replay, **End** to skip to the final event, and **q** to close. Replay reads the systems from the recording and shows the last 12 output lines. The historical fixture contains sanitized admin migration, deployment notification, upgrade, and rollout messages. Release, resource, and worker identifiers are replaced with examples. The timestamps, `deploying admin` marker, completion marker and exit status are synthetic. The PTY spec also exercises an injected failure and a truncated file.

The [recorder handoff](recorder-prompt.md) defines the JSONL format for capturing future runs in the original Ruby tool.
