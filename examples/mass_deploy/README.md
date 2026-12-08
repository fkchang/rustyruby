# Offline mass-deploy TUI

`tui.rb` is a compiled Ruby application for two explicit offline modes:

- `--test` shows the original seeded choice: admin and billing-engine are deployable; labs is reported as deployed separately. Confirm with `y`, cancel with `n`, and quit with `q` or Ctrl+C. The fixed test durations are 2 seconds for admin and 3 seconds for billing-engine. Admin starts alone; the remaining services start together after it completes. The table shows measured elapsed time to two decimal places.
- `--replay FILE` reads one v1 JSONL recording as a single global timeline. It accepts a header containing several services and preserves event order at equal timestamps. It does not reschedule one recording per service or run a subprocess. A missing exit, malformed event, nonzero exit, or zero exit without every service's completion marker fails visibly.

No other CLI mode runs. Neither mode contacts Jira, deploys, records, or invokes speech. The original `app.rb`, `workflow.rb`, `deployments.rb`, and `replay_runner` remain historical examples and are not loaded by this app.

## Build from installed gems

Copy `Gemfile`, `Gemfile.lock`, `tui.rb`, `model.rb`, `replay.rb`, and a JSONL fixture into a disposable directory. Install the `ruby2rust` and `ruby2rust-ratatui` gems there. From that directory:

```sh
bundle lock --local
CARGO_NET_OFFLINE=true ruby2rust build tui.rb --out mass_deploy_tui
./mass_deploy_tui --test
./mass_deploy_tui --replay admin-v4512.jsonl
```

The app requires only the packaged `ruby2rust/ratatui/widgets` feature and Ruby files beside it. It has no `--plugin`, inline Rust, checkout path, or special compiler entry point. Cargo may need online access on the first build if the pinned Ratatui dependencies are not cached.

Run the pure policy and validation tests under CRuby:

```sh
ruby test/model_test.rb
```

After compiling, run the PTY verifier from the repository root with `R2R_MASS_DEPLOY_BINARY=/absolute/path/to/mass_deploy_tui ruby spec/verify_mass_deploy_tui.rb`. Set `R2R_MASS_DEPLOY_FRAMES` to save text frames in a chosen directory. Rendering and terminal lifecycle are native only; `model.rb` and `replay.rb` are also ordinary CRuby code.

`ruby spec/verify_generic_extensions.rb` separately compares the non-deployment compiler operations under CRuby and native code. Set `R2R_GENERIC_CLI`, `R2R_GENERIC_RUBY`, `GEM_HOME`, and `GEM_PATH` to run it against an isolated installed compiler instead of the checkout CLI.

## Recorded compiler gaps

The first installed-gem Ruby probe was `JSON.parse(File.read(path).lines.fetch(0)).fetch("systems").is_a?(Array)`, which failed at `is_a?` with `unsupported call is_a?`; the following `.fetch(0).to_s` failed with `unsupported call to_s`. A model probe using `statuses.fetch(index)` failed with `array index must be a nonnegative integer literal`. `Process.clock_gettime(Process::CLOCK_MONOTONIC, :millisecond)` failed with `unsupported or undefined call clock_gettime`, and a marker probe using `line.start_with?("billing")` failed with `unsupported or undefined call start_with?`. Generic library operations now cover these forms. `examples/programs/generic_extensions.rb` exercises them without deployment code; `examples/tutorials/table/direct.rb` exercises the reusable table widget.

The native monotonic clock starts at its first call, whereas CRuby reports the platform monotonic clock's own epoch. This app uses only differences between readings. JSON `.to_s` is currently supported for a validated JSON string and `.to_i` for a validated signed integer; other JSON scalar conversions are outside this compiler subset. Dynamic array `fetch` accepts nonnegative indices and checks bounds; negative Ruby indices are outside this subset.
