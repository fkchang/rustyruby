# Does a shorter CLI response help on RustyMotion work?

Five small implementation tasks, three arms, one run per combination.
This is a pilot. All figures below are sums across the same five tasks.

| Workflow | Responses | Shell calls | Seconds | Input + output | Cached share of input | Uncached usage | Strict passes |
|---|---:|---:|---:|---:|---:|---:|---:|
| Original CLI | 26 | 24 | 93.59 | 408,419 | 92.73% | 31,886 | 4/5 |
| Compact | 24 | 24 | 77.77 | 356,288 | 93.82% | 23,826 | 4/5 |
| Compact with optional discovery hint | 28 | 21 | 90.32 | 414,057 | 95.26% | 21,770 | 4/5 |

Uncached usage = input − cached input + output. The reported model responses
were reconciled with Codex turn totals. This does not measure subscription cost.
[Session totals](results.jsonl) include raw input and cache counts.

| Task | Original uncached | Compact | With hint |
|---|---:|---:|---:|
| Nodding gesture | 6,057 | 5,073 | 4,590 |
| Speech clock | 7,333 | 5,276 | 4,533 |
| Wipe transition | 6,003 | 2,696 | 4,468 |
| Speed control arithmetic | 6,779 | 5,623 | 3,121 |
| Repair reversed rise | 5,714 | 5,158 | 5,058 |

Compact reduced uncached usage on all five tasks. It used 12.8% fewer
total tokens and 16.9% less time. Adding the hint had the lowest uncached
usage but the highest total tokens and response count. Its higher cache hit
rate matters. Four hinted agents used find, one used show, and one skipped
both. All ten other sessions used map. Keep discovery available on demand.

All 16 visible check invocations passed, including one repeat. There were
zero observed compile failures to reduce. Every arm missed the same strict
hidden gesture check. At ticks 350 and 450 all produced 16 and 3 instead
of 17 and 4. The oracle subtracted a rounded rising value. The agents
rounded a descending value. Either satisfies the unspecified rounding in
the prompt. All 15 pass if those two values are accepted. We kept the
original strict grades.

## Scope and replay

The fixtures use six drawing helpers from the local RustyMotion checkout
at da013b5. Each session edits lib/motion.rb, builds a real native program
and checks output. The harness replaces the driver with hidden cases and
rebuilds after the agent finishes. These are isolated helper changes.
No GUI build, real speech, video render or aesthetic evaluation was scored.
Only the rise task starts with a broken implementation. No personal assets
or voice data are needed.

Use a trusted copy of that Motion revision, a checkout with 99934fc in git
history, Ruby 3.4+, Rust and a signed-in Codex CLI. The commands below spend
model usage. Keep RUN outside the repository. Agent events and working files
are local. The summary writes results.jsonl alongside the scripts.

```sh
export LC_ALL=en_US.UTF-8 CARGO_BUILD_JOBS=2
export M=/path/to/rustyruby-motion/packages/rustymotion
export RUN="$(mktemp -d)" BASE="$(mktemp -d)"
git archive 99934fc bin lib | tar -x -C "$BASE"
ruby experiments/agent_output/run.rb gesture:baseline speech:baseline transition:baseline control:baseline scene:baseline
ruby experiments/agent_output/run.rb control:compact scene:compact transition:compact speech:compact gesture:compact
ruby experiments/agent_output/run.rb transition:discovery gesture:discovery control:discovery scene:discovery speech:discovery
ruby experiments/agent_output/summarize.rb "$RUN"
```

The study used Codex CLI 0.179.0, gpt-6.2-sol, low reasoning, ephemeral
workspace-write sessions and the shared [study flags](../map_matched/run.rb).
Baseline used the original binary with normal output. The compact arms
pinned the format to isolate rendering from environment detection. The
plain compact prompt matched baseline. The last arm added one suggestion.
The arms started in the order above with partial overlap during development.
Changes during collection included help, diagnostics and discovery. The
ordinary map formatting stayed fixed for the compact arms. Two setup
attempts before collection were excluded due to locale and output reuse
issues. The corrected harness forces replacement of the disposable binary.

This small, unblinded, nonrandomized run cannot isolate prompt caching,
order, concurrent load or model variation. Repeat in randomized blocks on
larger tasks before predicting savings. Time excludes the hidden replay.

## Output regression checks

Run `ruby spec/verify_cli_output.rb` for behavior. With Python and tiktoken
available, run `python3 experiments/agent_output/budgets.py` to check
o200k_base token ceilings and required facts. This optional development
check adds no dependency to the compiler. Those counts measure output
strings alone. They differ from actual agent usage above.
