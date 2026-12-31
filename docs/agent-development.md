# Developing RustyRuby with an AI agent

**Start with the smallest question the compiler can answer.** If you know which method needs work, ask for that method and its immediate neighbors. If you already know the edit, make it and run the project's checks. In the repair pilot the original check command used the fewest model responses.

## Where RustyRuby stands against Blood

Blood inspired several of these workflows. The comparison below asks which jobs a RustyRuby developer can do today. **Every measurement compares RustyRuby workflows on the same task. We did not benchmark RustyRuby against Blood.** A dash means the study didn't measure that outcome. The experiment links refer to the source checkout.

| Job | Blood reference | RustyRuby status |
|---|---|---|
| Find APIs and callers | [Compiler queries](https://github.com/anomalyco/blood/blob/dev/skills/blood/SKILL.md) | **Available** for supported programs. `map` resolves calls and `catalog` indexes common receivers. |
| Check an edit | [Incremental checking](https://github.com/anomalyco/blood) | **Partial.** Unchanged syntax trees are reused. Changed entries are analyzed again. |
| Select and reuse tests | [Testing](https://github.com/anomalyco/blood/blob/dev/docs/guide/testing.md) | **Available with limits.** File selection and individual pure passes are separate modes. |
| Track external dependencies | [Services and effects](https://github.com/anomalyco/blood/blob/dev/docs/guide/effects.md) | **Partial.** Read inferred effects. No language-level service replacement. |
| Express ownership | [Borrows and moves](https://github.com/anomalyco/blood/blob/dev/docs/guide/ownership.md) | **Partial.** Local borrowing, explicit borrow checks and Rust output. Cross-helper analysis is experimental. |
| Find small failing inputs | [Properties and replay](https://github.com/anomalyco/blood/blob/dev/docs/guide/testing.md) | **Pilot.** Seeded matcher comparison and row replay. General shrinking is open. |
| Enforce allocation limits | [Performance budgets](https://github.com/anomalyco/blood/blob/dev/docs/guide/perf.md) | **Open.** We measure selected workloads. No enforced allocation budget. |

### What changed for the agent?

Each row compares the named workflow with the baseline in the second column. Lower is better for time and tokens. Uncached usage means input minus cached input, plus output. It is a useful measure of work sent through the model. It does not predict a subscription limit or price.

| Capability | RustyRuby workflow and baseline | Agent time | Total tokens | Uncached usage | Correctness or tradeoff |
|---|---|---:|---:|---:|---|
| Caller discovery | [Full map vs source alone](../experiments/map_matched/results.md), 20 read-only tasks | −16.3% | −19.8% | **+16.4%** | 20 vs 18 strict passes. The baseline reached 19 if redundant edits were ignored. |
| Method signatures and links | [Full map vs no map](../experiments/map_build/results.md), six build tasks | −10.6% | −14.3% | +1.5% | Both passed 6/6 after repairs. |
| Definition lookup | [Compact index vs no map](../experiments/map_build/results.md), same builds | −10.7% | −15.1% | −15.4% | Best time by a small margin. |
| Focused navigation | [Compact map with known focus vs no map](../experiments/map_build/results.md) | −8.2% | −18.8% | **−25.2%** | 18 vs 23 shell calls. All four groups passed 3/6 on the first check. |
| API discovery, diagnostics and inference | [New compiler plus targeted catalog notes vs previous compiler](../experiments/catalog_feedback/results.md) | −11.4% | −22.1% | **+24.6%** | Five failed builds fell to zero. Both passed 6/6. The study bundled three changes. |
| Test reuse based on effects | [Cached vs full tests](../experiments/effect_cache/results.md), six changes | **+9.1%** | +13.6% | +15.6% | Seven vs four compile failures before regression tests ran. Both passed 6/6. |
| Automatic prompt preparation | [Stable prefix and selected notes vs previous prompt](../experiments/prompt_repeats/results.md), 18 pairs | +0.6% | +5.5% | +6.1% | Both passed 18/18. Input cache hit rates were about 94% in both groups. |

### Does adding a repair step help?

[All 36 sessions](../experiments/mcp_repair/results.md) passed the visible checks, independent hidden cases and the uncached regression suite. Each workflow ran six ordinary edits and three deliberately introduced compatibility problems. The original workflow gave agents a check command and let them resolve failures themselves.

| Workflow | Completed model responses | Agent time | Uncached usage | Sessions with automatic writes |
|---|---:|---:|---:|---:|
| Original check | **57** | **205.9 s** | **46,360** | 0 |
| CLI repair before checking | 59 | 209.6 s | 49,373 | 4 |
| MCP repair before checking | 67 | 216.3 s | 55,327 | 2 |
| Repair inside the check script, later follow-up | 59 | 225.9 s | 52,707 | 3 |

The command-line interface (CLI) used **11.9% fewer model responses and 10.8% less uncached usage** than the Model Context Protocol (MCP) workflow. All nine CLI agents consulted help. An agent could combine a repair and a check in one shell command. The MCP server left native checks to the shell. On the three deliberately broken tasks alone, MCP used 23 responses and the CLI used 24. Choose the interface that fits the client. The evidence favors keeping repair available when needed.

### What changed inside the compiler?

These timings measure local computer work. A faster test command can coincide with a slower agent session, as the cache study above illustrates.

| Capability | Current coverage | Baseline → measured result | Limit |
|---|---|---|---|
| [Ruby checking](../experiments/fast_feedback/README.md) | `check` runs Ruby analysis and generates Rust in memory. | Native build → check on Red Leader **312 → 128 ms**. Method index **271 → 129 ms**. | Invalid slices took 123 ms both ways. Ruby already rejected them before rustc. |
| [Incremental checks](../experiments/fast_feedback/README.md) | `check --watch` retains syntax trees and rechecks dependent entries. | **63 ms** median from save to report over ten edits. | The watcher still analyzes the affected entry. No per-method type cache. |
| [Affected tests](../experiments/fast_feedback/README.md) | `test --affected FILE` follows transitive source imports. | Three files → one selected file **987 → 463 ms**. | Narrower coverage. Runtime inputs are outside the graph. |
| [Individual test caching](../experiments/effect_cache/results.md) | `test --cached` can reuse successful pure examples. | Same 12 final programs **24.56 → 11.88 s**, **51.6% less**. | Reused 103/180 examples. Unknown and external effects run again. |
| [Persistent compiler](../experiments/repair_service/README.md) | `serve` shares checks and navigation across requests. | Failed check, client edit and recheck **271.49 ms** in two processes, **115.76 ms** watching, **4.52 ms** warm service. | Startup took 134 ms. One small program, seven cycles. |
| [CRuby differential checks](engineering/method-map-checks.md) | Seeded Red Leader inputs and single-row replay. | **509/509** matches for each of two seeds. | Some fixed cases overlap. Coverage is specific to the matcher. |
| [Ownership and borrowing](engineering/ruby-to-rust-performance.md) | Local analysis and optional borrow directives. | A 4 KiB hash-value check fell from **92.94 to 8.99 ns** per call. | A runtime microbenchmark. Adding RBS to five already inferred methods produced identical Rust. |
| [Borrowing across helpers](../experiments/ownership/escape/README.md) | Experimental analysis. | 250 requests took **10.86 ms** originally, **5.57 ms** with local analysis and **5.25 ms** across helpers. | Single-request timings overlapped. The local pass is available today. |

### What remains open?

The CLI/MCP comparison and CRuby checks are RustyRuby research choices. The last column lists proposals, not released features.

| Capability | RustyRuby today | Smallest useful next experiment |
|---|---|---|
| [Property testing and shrinking](https://github.com/anomalyco/blood/blob/dev/docs/guide/testing.md) | Seeded input replay for one app. No general shrinker. | Inject a known mismatch and reduce it to a standalone Ruby program that still fails. |
| [Performance budgets](https://github.com/anomalyco/blood/blob/dev/docs/guide/perf.md) | Repeatable benchmarks and inspection of emitted Rust. | Count allocations on a known borrowed lookup and confirm a deliberate copy fails the budget. |
| [Effects and service substitution](compiler-guide.md#reuse-individual-native-test-passes) | Inferred effects limit test reuse. They grant no permissions. | Replace a clock with a deterministic test implementation and verify that real clock reads remain uncached. |
| [Contracts](tutorials/contracts.md) | Inline RBS and checked borrowing for supported signatures. | Reject a known invalid literal at a method boundary without rejecting an unknown value prematurely. |
| [Structured concurrency](compiler-guide.md#concurrency-review) | Ordered parallel maps and capture checks. | Test bounded cancellation and cleanup with a failing worker. |
| [Compiler self-navigation](method-map.md) | Maps supported applications. Parts of the compiler use unsupported CRuby libraries. | Compare a Prism-only source index against known compiler call sites. Mark uncertain dispatch explicitly. |
| Reactive repair | Preview and opt-in application exist. The integrated pilot invoked repair before each check. | Invoke repair only after an eligible failure and compare with the unchanged check workflow. No `verify --repair` command exists yet. |

## Try the workflow

From the compiler checkout, follow one scoring rule into its callers. In an installed application use `rustyrb` and your own entry file.

```sh
bin/rustyrb map --compact --focus 'qualifies?' examples/score_report/list.rb
bin/rustyrb catalog 'Array#include?'
bin/rustyrb check --json examples/score_report/list.rb
printf 'Ada,95\nMax,80\nCy,72\n' | bin/rustyrb run examples/score_report/list.rb
```

The map should include `qualifies?`, `classify` and `qualifying`. The report should show Ada and Max. To check behavior independently, pipe the same input into `ruby examples/score_report/list.rb`.

* **Know the edit already?** Use your usual build and tests. A separate check before every build repeats work.
* **Need a location?** Start with [compact navigation](method-map.md). Drop `--compact` for signatures. Drop `--focus` to inspect callers outside the immediate neighborhood.
* **Stuck on a rejection?** Run `rustyrb repair --help`, then preview. Review the proposed changes before authorizing writes. [Repair scope and MCP setup](compiler-guide.md#repair-a-program-before-running-tests).
* **Editing repeatedly?** Choose [watch mode, affected files or cached examples](compiler-guide.md#check-an-edit-before-building) according to the question. Run the ordinary full suite before shipping.
* **Sharing this workflow?** `rustyrb skills` lists the four bundled guides. In an application use `rustyrb skills install`. If your copies differ, use `--to` with a fresh directory and compare them first.

## How to read the evidence

The [six agent studies](../experiments/README.md) recorded **160 sessions** on overlapping tasks. The first used read-only answers. Later studies required actual edits, builds and repairs. These are small pilots on one model family. Do not add the percentages, infer billing from token totals or assume a change will transfer to your application. The experiment directories contain protocols, per-task results and replay commands. No model calls are needed to read or regenerate the saved reports.
