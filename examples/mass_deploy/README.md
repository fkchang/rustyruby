# Mass-deploy TUI

`tui.rb` is a compiled Ruby application with two offline modes and one explicit live mode:

- `--test` shows the original seeded choice: admin and billing-engine are deployable; labs is reported as deployed separately. Confirm with `y`, cancel with `n`, and quit with `q` or Ctrl+C. The fixed test durations are 2 seconds for admin and 3 seconds for billing-engine. Admin starts alone; the remaining services start together after it completes. The table shows measured elapsed time to two decimal places.
- `--replay FILE` reads one v1 JSONL recording as a single global timeline. It accepts a header containing several services and preserves event order at equal timestamps. It does not reschedule one recording per service or run a subprocess. A missing exit, malformed event, nonzero exit, or zero exit without every service's completion marker fails visibly.
- `--live ORIGINAL_REPO` through the shipped `launch` script starts read-only candidate discovery, displays the canonical selected systems and notes, then waits for `y`. Only `y` after the selection is visible launches one original `bin/mass-deploy` process with the whole selected list. The original runner owns admin-first scheduling and concurrent remaining services. `n` or `q` before confirmation launches no runner. During an active runner, `q` is disabled; Ctrl+C deliberately interrupts its process group and reports failure. Interruption cannot roll back external operations already submitted.

There is no default live fallback. The offline modes do not contact Jira, deploy, record, or invoke speech. Live mode uses `live_bridge.rb` with the original repository's Ruby runtime, `bin/deploy_string`, canonical `lib/system_list.rb`, and `bin/mass-deploy`. The runner may invoke speech; the compiled UI does not duplicate it. The original `app.rb`, `workflow.rb`, `deployments.rb`, and `replay_runner` remain historical examples and are not loaded by this app.

## Build from installed gems

Copy `Gemfile`, `Gemfile.lock`, `tui.rb`, `model.rb`, `replay.rb`, `live_tui.rb`, `live_discovery.rb`, `live_bridge.rb`, and `launch` into a disposable directory. Copy `admin-v4512.jsonl` too if you want to run the replay command below. Install the `ruby2rust`, `ruby2rust-ratatui`, and `ruby2rust-process-stream` gems there. From that directory:

```sh
bundle lock --local
CARGO_NET_OFFLINE=true ruby2rust build tui.rb --out mass_deploy_tui
./mass_deploy_tui --test
./mass_deploy_tui --replay admin-v4512.jsonl
./launch --live /absolute/path/to/original/rancher-deploy-tool
```

The launcher resolves its sibling `mass_deploy_tui` binary and `live_bridge.rb` so the three files can be moved together. The internal binary CLI is `--live ORIGINAL_REPO BRIDGE_PATH`; the launcher supplies that path for normal use. `target/mass-deploy` is the launcher in this checkout, with `target/mass_deploy_tui` and `target/live_bridge.rb` beside it. The compiled UI itself runs without Ruby, but live discovery and the original runner require Ruby, Bundler, the original repository, and its runtime credentials. `ruby` and `bundle` must resolve in `PATH` to the intended original runtime. The bridge removes inherited consumer `BUNDLE_GEMFILE` and `RUBYOPT` before discovery, then sets the original Gemfile for the one runner. It captures discovery debug output without showing raw Jira responses. The app has no `--plugin`, inline Rust, checkout binding path, or special compiler entry point. Cargo may need online access on the first build if pinned dependencies are not cached.

From `examples/mass_deploy` in the source checkout, run the pure policy and validation tests under CRuby. The disposable production bundle does not include `test/`:

```sh
ruby test/model_test.rb
ruby test/live_discovery_test.rb
ruby test/live_bridge_test.rb
```

After compiling, run the PTY verifier from the repository root with `R2R_MASS_DEPLOY_BINARY=/absolute/path/to/mass_deploy_tui ruby spec/verify_mass_deploy_tui.rb`. Set `R2R_MASS_DEPLOY_FRAMES` to save text frames in a chosen directory. Rendering and terminal lifecycle are native only; `model.rb` and `replay.rb` are also ordinary CRuby code.

The live verifier runs only temporary fake original repositories: `R2R_MASS_DEPLOY_BINARY=/absolute/path/to/mass_deploy_tui R2R_MASS_DEPLOY_BRIDGE=/absolute/path/to/live_bridge.rb ruby spec/verify_mass_deploy_live.rb`. It checks confirmation guards, exact one runner invocation, streaming/failure status, terminal restoration, and process-group cleanup on a fake child. No original discovery or deployment command is run by this verifier.

`ruby spec/verify_generic_extensions.rb` separately compares the non-deployment compiler operations under CRuby and native code. Set `R2R_GENERIC_CLI`, `R2R_GENERIC_RUBY`, `GEM_HOME`, and `GEM_PATH` to run it against an isolated installed compiler instead of the checkout CLI.

## Recorded compiler gaps

The first installed-gem Ruby probe was `JSON.parse(File.read(path).lines.fetch(0)).fetch("systems").is_a?(Array)`, which failed at `is_a?` with `unsupported call is_a?`; the following `.fetch(0).to_s` failed with `unsupported call to_s`. A model probe using `statuses.fetch(index)` failed with `array index must be a nonnegative integer literal`. `Process.clock_gettime(Process::CLOCK_MONOTONIC, :millisecond)` failed with `unsupported or undefined call clock_gettime`, and a marker probe using `line.start_with?("billing")` failed with `unsupported or undefined call start_with?`. Generic library operations now cover these forms. `examples/programs/generic_extensions.rb` exercises them without deployment code; `examples/tutorials/table/direct.rb` exercises the reusable table widget.

For live mode, a boolean `attr_reader` used as a condition initially failed `expected boolean condition`; the generic referenced-boolean lowering is exercised by `examples/programs/boolean_reader.rb`. `frame.area.width` initially failed `unknown native operation width`; the reusable Ratatui rectangle operation and non-deploy table tutorial now exercise it. The first full live build then found a moved native command builder local; using separate discovery and runner builder locals fixed the application code. No deployment-specific compiler entry was added.

The native monotonic clock starts at its first call, whereas CRuby reports the platform monotonic clock's own epoch. This app uses only differences between readings. JSON `.to_s` is currently supported for a validated JSON string and `.to_i` for a validated signed integer; other JSON scalar conversions are outside this compiler subset. Dynamic array `fetch` accepts nonnegative indices and checks bounds; negative Ruby indices are outside this subset.
