# Method navigation and matcher parity

Can the compiler tell us which Red Leader helpers to inspect, and can we
replay one disagreement between CRuby and the compiled matcher?

Checked on Apple Silicon macOS with CRuby 3.4.10 and rustc 1.92.0, starting
at `0026c27`. Run these commands from this change's checkout with RBS 4.x.

```sh
export CARGO_BUILD_JOBS=2
export LC_ALL=en_US.UTF-8
ruby bin/rustyrb doctor
ruby bin/rustyrb map examples/chat_canvas/hosted/match.rb
ruby bin/rustyrb map --json examples/chat_canvas/hosted/match.rb
ruby bin/rustyrb explain examples/chat_canvas/hosted/match.rb:25
ruby spec/verify_method_map.rb
ruby spec/verify_matcher_parity.rb
MATCH_SEED=89 ruby spec/verify_matcher_parity.rb
MATCH_ROW=87 MATCH_SEED=4512 ruby spec/verify_matcher_parity.rb
for check in contracts method_arguments mutable_objects struct_records parallel_io parallel_output parallel_captures
do
  ruby "spec/verify_${check}.rb" || exit 1
done
```

## Results

All focused checks above passed. The [map](../method-map.md) found four
definitions in [the matcher](../../examples/chat_canvas/hosted/match.rb).
Top-level code calls `match_lines`, which calls `cost` and `topics`.
Only `cost` calls `word_cost`. The source explanation for line 25 showed
two borrowed strings and an integer result. The fixture checks byte-identical
JSON for absolute and relative invocations, two classes with the same method
name as a helper and a built-in, block scope, unused methods, unknown and
dynamic calls, and a second file loaded with `require_relative`.

Each parity run builds one temporary executable, feeds both programs the
same input once and checks successful exits, empty stderr and matching
output lines. The existing fixture mixes nine fixed rows with 250 pairs of
seeded topic and search rows, including Unicode and repeated words. The
CRuby child uses UTF-8 even when the parent locale is ASCII.

| Seed | Rows matched | Output SHA-256 |
| --- | ---: | --- |
| 4512 | 509 | `d821fe3f58e33c29e0b35b03c535e00ccd2415ea00cf38d7c40ca186507fd324` |
| 89 | 509 | `2e366182b043750371b4ed3159830e02718a3eb8cd5672597d6e7798c2476414` |

Seed 4512 also matched both input and output fingerprints in the
[existing baseline](../../examples/chat_canvas/scale/matcher/baseline.json).
For a negative control, replace one answer in memory after the normal check.

```sh
ruby -r ./spec/verify_matcher_parity -e '
  input = MatcherStudy.parity_cases
  expected = MatcherStudy.run(RbConfig.ruby, "-EUTF-8", MatcherStudy::SOURCE, input: input)
  rows = expected.lines
  rows[86] = "injected mismatch\n"
  MatcherParity.compare(input, expected, rows.join, 4512, nil)
'
```

This intentionally fails at row 87, shows the tab-separated input, the
expected `-1` and the injected value, and prints the single-row replay
above. The unmodified row passed. Replay the full seed for order-dependent
failures or extra output. The two seeds exercise one application and share
fixed cases. The full repository suite was not run. No productivity or
performance gain has been measured. The next experiment should compare
matched tasks with and without map output under identical budgets and tests.

## Change locations

* [CLI](../../bin/rustyrb) and [dispatch](../../lib/rustyruby/commands.rb)
  accept `map [--json] ENTRY.rb`.
* [Program](../../lib/rustyruby/program.rb) handles the small search path.
  [Application](../../lib/rustyruby/application.rb) supplies definitions and
  source locations. [Helpers](../../lib/rustyruby/app_rules.rb),
  [instances](../../lib/rustyruby/app_objects.rb) and
  [block calls](../../lib/rustyruby/app_helper_blocks.rb) report resolved
  identities to the [collector](../../lib/rustyruby/method_map.rb).
* [Navigation checks](../../spec/verify_method_map.rb) and
  [matcher parity](../../spec/verify_matcher_parity.rb) run from
  [verify.rb](../../spec/verify.rb). The [existing generator](../../examples/chat_canvas/scale/matcher/run.rb)
  now accepts a seed and retains the study default.
