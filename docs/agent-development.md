# Developing RustyRuby with an AI agent

**Start with the smallest question the compiler can answer.** If you know which method needs work, ask for that method and its immediate neighbors. If you already know the edit, make it and run the project's checks. In the repair pilot the original check command used the fewest model responses.

The Blood investigation is complete. The four [developer workflows](developer-tools.md)
and bundled skills are maintained with the compiler. Use `rustyrb COMMAND --help`
for examples. Future experiments should start with a concrete development
problem and compare against the simplest command that solves it.

## Where RustyRuby stands against Blood

Blood inspired several of these workflows. The comparison below asks which jobs a RustyRuby developer can do today. **Every measurement compares RustyRuby workflows on the same task. We did not benchmark RustyRuby against Blood.** A dash means the study didn't measure that outcome. The experiment links refer to the source checkout.

| Job | Blood reference | RustyRuby status |
|---|---|---|
| Trim CLI output | [Agent CLI defaults](https://github.com/anomalyco/blood/blob/fd2cb92d37ba8a61319402119a7910784748ff52/compiler/drive/cli.blood#L834-L839) | **Available.** Recognized agent environments select compact text. Explicit modes override detection. |
| Request one answer | [Targeted inspection](https://github.com/anomalyco/blood/blob/dev/skills/blood/SKILL.md) | **Partial.** Local Ruby and built-ins via find, show and guide. No package search. |
| Find APIs and callers | [Compiler queries](https://github.com/anomalyco/blood/blob/dev/skills/blood/SKILL.md) | **Available** for supported programs. `map` resolves calls and `catalog` indexes common receivers. |
| Check an edit | [Incremental checking](https://github.com/anomalyco/blood) | **Partial.** Unchanged syntax trees are reused. Changed entries are analyzed again. |
| Select and reuse tests | [Testing](https://github.com/anomalyco/blood/blob/dev/docs/guide/testing.md) | **Available with limits.** File selection and individual pure passes are separate modes. |
| Track external dependencies | [Services and effects](https://github.com/anomalyco/blood/blob/dev/docs/guide/effects.md) | **Partial.** Read inferred effects. No language-level service replacement. |
| Express ownership | [Borrows and moves](https://github.com/anomalyco/blood/blob/dev/docs/guide/ownership.md) | **Partial.** Local borrowing, explicit borrow checks and Rust output. Cross-helper analysis is experimental. |
| Find small failing inputs | [Properties and replay](https://github.com/anomalyco/blood/blob/dev/docs/guide/testing.md) | **Available for line processors.** `parity` compares native output to CRuby and reduces a differing row. |
| Enforce allocation limits | [Performance budgets](https://github.com/anomalyco/blood/blob/dev/docs/guide/perf.md) | **Available in standalone native tests.** Count allocation requests per example or block. No byte or time limits. |
| Navigate compiler code | [Compiler queries](https://github.com/anomalyco/blood/blob/dev/skills/blood/SKILL.md) | **Partial.** `map --source` indexes ordinary Ruby without running it. Links are lexical candidates. |
| Repair an edit during a build | [Development workflow](https://github.com/anomalyco/blood/blob/dev/skills/blood/SKILL.md) | **RustyRuby workflow.** `verify --repair` can write fixes after eligible compiler errors. It leaves other errors to the developer. |

See the [four workflows and their limits](developer-tools.md). The source index and reactive build are RustyRuby design choices. The references describe related development tasks in Blood.

### What changed for the agent?

Each row compares the named workflow with the baseline in the second column. Lower is better for time and tokens. Uncached usage means input minus cached input, plus output. It is a useful measure of work sent through the model. It does not predict a subscription limit or price.

| Capability | RustyRuby workflow and baseline | Agent time | Total tokens | Uncached usage | Correctness or tradeoff |
|---|---|---:|---:|---:|---|
| Automatic formatting | [Pinned compact vs original CLI](../experiments/agent_output/README.md), five RustyMotion helper edits | −16.9% | −12.8% | **−25.3%** | 26 → 24 responses. Both scored 4/5 strict. |
| Discovery hint | [Compact plus hint vs original CLI](../experiments/agent_output/README.md), same edits | −3.5% | +1.4% | **−31.7%** | 26 → 28 responses. Higher prompt cache reuse. Same strict score. |
| Caller discovery | [Full map vs source alone](../experiments/map_matched/results.md), 20 read-only tasks | −16.3% | −19.8% | **+16.4%** | 20 vs 18 strict passes. The baseline reached 19 if redundant edits were ignored. |
| Method signatures and links | [Full map vs no map](../experiments/map_build/results.md), six build tasks | −10.6% | −14.3% | +1.5% | Both passed 6/6 after repairs. |
| Definition lookup | [Compact index vs no map](../experiments/map_build/results.md), same builds | −10.7% | −15.1% | −15.4% | Best time by a small margin. |
| Focused navigation | [Compact map with known focus vs no map](../experiments/map_build/results.md) | −8.2% | −18.8% | **−25.2%** | 18 vs 23 shell calls. All four groups passed 3/6 on the first check. |
| API discovery, diagnostics and inference | [New compiler plus targeted catalog notes vs previous compiler](../experiments/catalog_feedback/results.md) | −11.4% | −22.1% | **+24.6%** | Five failed builds fell to zero. Both passed 6/6. The study bundled three changes. |
| Test reuse based on effects | [Cached vs full tests](../experiments/effect_cache/results.md), six changes | **+9.1%** | +13.6% | +15.6% | Seven vs four compile failures before regression tests ran. Both passed 6/6. |
| Automatic prompt preparation | [Stable prefix and selected notes vs previous prompt](../experiments/prompt_repeats/results.md), 18 pairs | +0.6% | +5.5% | +6.1% | Both passed 18/18. Input cache hit rates were about 94% in both groups. |

The [15-session pilot](../experiments/agent_output/README.md) supports compact
output as a default. All arms compiled on the first visible check and missed
the same hidden integer rounding choice. Prompt order and cache differences
limit attribution. These were helper tasks compiled to Rust, with no video
render or desktop interaction. Do not require discovery on every edit.

### Does adding a repair step help?

[All 36 sessions](../experiments/mcp_repair/results.md) passed the visible checks, independent hidden cases and the uncached regression suite. Each workflow ran six ordinary edits and three deliberately introduced compatibility problems. The original workflow gave agents a check command and let them resolve failures themselves.

| Workflow | Completed model responses | Agent time | Uncached usage | Sessions with automatic writes |
|---|---:|---:|---:|---:|
| Original check | **57** | **205.9 s** | **46,360** | 0 |
| CLI repair before checking | 59 | 209.6 s | 49,373 | 4 |
| MCP repair before checking | 67 | 216.3 s | 55,327 | 2 |
| Repair inside the check script, later follow-up | 59 | 225.9 s | 52,707 | 3 |

The command-line interface (CLI) used **11.9% fewer model responses and 10.8% less uncached usage** than the Model Context Protocol (MCP) workflow. All nine CLI agents consulted help. An agent could combine a repair and a check in one shell command. The MCP server left native checks to the shell. On the three deliberately broken tasks alone, MCP used 23 responses and the CLI used 24. Choose the interface that fits the client. The evidence favors keeping repair available when needed.

### Do the four new tools help?

[Two rounds, 48 sessions](../experiments/developer_tools/README.md) compared main at `355b389` with the new tools at `b989b56`. Each cell runs from the original workflow to the new one. We counted completed model responses and added the seconds across sessions.

| Task and new tool | Responses | Seconds | Uncached tokens | Result |
|---|---:|---:|---:|---|
| 12 ordinary edits with `verify --repair` | 68 → 66 | 259.8 → 254.1 | 87,570 → 90,003 | 2 → 0 failed builds. Both passed 12/12. |
| 6 compatibility edits with the same command | 43 → 48 | 164.4 → 178.4 | 52,217 → 57,223 | 14 → 3 failed builds. Both passed 6/6. |
| **All 18 application pairs** | **111 → 114** | **424.2 → 432.5** | **139,787 → 147,226** | **18/18 in both groups**, including hidden cases and fresh tests. |
| Find direct compiler callers with `map --source` | 6 → 8 | 18.5 → 25.6 | 11,723 → 14,420 | Both found all six callers twice. Text search won on time. |
| Reduce an output mismatch with `parity` | 9 → 8 | 24.5 → 23.5 | 11,653 → 11,749 | 0 → 2 in-range duplicate witnesses. Both controls found a different failure. |
| Remove a copy with `assert_allocations` | 11 → 27 | 36.4 → 81.0 | 15,898 → 18,465 | Both passed 2/2. Inspecting emitted Rust first was faster. |

**Use repair when fewer interruptions matter.** The checker reported 16 → 3 failed builds and 0 → 5 failed behavior checks before the final passes. Seven original build failures came from one session. Removing that pair leaves 9 → 2. Repair wrote changes in seven sessions. Across application tasks, time rose 2.0% and uncached usage rose 5.3%. The workflows included different skill text, so the study cannot isolate its contribution.

**Use the other tools for specific questions.** The three exercises each had only two pairs and explicit hints. The shrinking prompt allowed any integer. Both controls returned `[9223372036854775808]`, which CRuby accepts and native parsing rejects. Both tool sessions returned `[0,0]`, which reproduces the intended output difference. Counting any divergence gives both workflows 2/2. See the [per-task results](../experiments/developer_tools/results.md).

### What changed inside the compiler?

These timings measure local computer work. A faster test command can coincide with a slower agent session, as the cache study above illustrates.

| Capability | Current coverage | Baseline → measured result | Limit |
|---|---|---|---|
| [Ruby checking](../experiments/fast_feedback/README.md) | `check` runs Ruby analysis and generates Rust in memory. | Native build → check on Red Leader **312 → 128 ms**. Method index **271 → 129 ms**. | Invalid slices took 123 ms both ways. Ruby already rejected them before rustc. |
| [Incremental checks](../experiments/fast_feedback/README.md) | `check --watch` retains syntax trees and rechecks dependent entries. | **63 ms** median from save to report over ten edits. | The watcher still analyzes the affected entry. No per-method type cache. |
| [Affected tests](../experiments/fast_feedback/README.md) | `test --affected FILE` follows transitive source imports. | Three files → one selected file **987 → 463 ms**. | Narrower coverage. Runtime inputs are outside the graph. |
| [Individual test caching](../experiments/effect_cache/results.md) | `test --cached` can reuse successful pure examples. | Same 12 final programs **24.56 → 11.88 s**, **51.6% less**. | Reused 103/180 examples. Unknown and external effects run again. |
| [Persistent compiler](../experiments/repair_service/README.md) | `serve` shares checks and navigation across requests. | Failed check, client edit and recheck **271.49 ms** in two processes, **115.76 ms** watching, **4.52 ms** warm service. | Startup took 134 ms. One small program, seven cycles. |
| [Line parity](../experiments/developer_tools/local.json) | Two seeds, 512 rows each. | **512/512** matches per seed. Removing `uniq` reduced to `0,0` twice. | Overlapping inputs. Checks output differences between successful runs. |
| [Allocation guard](../experiments/developer_tools/local.json) | 1,000 lookups of a 4 KiB string. | Copy → borrow **1,000 → 0** allocations. | Counts inside a test block. No timing claim. |
| [Compiler source index](../experiments/developer_tools/local.json) | 102 files, 1,092 method IDs. | Eight expected links verified. One CLI run took **357 ms**. | Spot check only. Dynamic receivers can be unresolved. |
| [CRuby differential checks](engineering/method-map-checks.md) | Seeded Red Leader inputs and single-row replay. | **509/509** matches for each of two seeds. | Some fixed cases overlap. Coverage is specific to the matcher. |
| [Ownership and borrowing](engineering/ruby-to-rust-performance.md) | Local analysis and optional borrow directives. | A 4 KiB hash-value check fell from **92.94 to 8.99 ns** per call. | A runtime microbenchmark. Adding RBS to five already inferred methods produced identical Rust. |
| [Borrowing across helpers](../experiments/ownership/escape/README.md) | Experimental analysis. | 250 requests took **10.86 ms** originally, **5.57 ms** with local analysis and **5.25 ms** across helpers. | Single-request timings overlapped. The local pass is available today. |

### What remains open?

The CLI/MCP comparison and CRuby checks are RustyRuby research choices. The last column lists proposals, not released features.

| Capability | RustyRuby today | Smallest useful next experiment |
|---|---|---|
| [Property testing and shrinking](https://github.com/anomalyco/blood/blob/dev/docs/guide/testing.md) | Bounded row reduction. | Preserve the failure category when reducing multi-row interactions. |
| [Performance budgets](https://github.com/anomalyco/blood/blob/dev/docs/guide/perf.md) | Standalone native allocation counts. | Test isolation with Cargo dependencies and custom allocators. |
| [Effects and service substitution](compiler-guide.md#reuse-individual-native-test-passes) | Inferred effects limit test reuse. They grant no permissions. | Replace a clock with a deterministic test implementation and verify that real clock reads remain uncached. |
| [Contracts](tutorials/contracts.md) | Inline RBS and checked borrowing for supported signatures. | Reject a known invalid literal at a method boundary without rejecting an unknown value prematurely. |
| [Structured concurrency](compiler-guide.md#concurrency-review) | Ordered parallel maps and capture checks. | Test bounded cancellation and cleanup with a failing worker. |
| [Compiler self-navigation](method-map.md) | Maps supported applications. Parts of the compiler use unsupported CRuby libraries. | Compare a Prism-only source index against known compiler call sites. Mark uncertain dispatch explicitly. |
| Reactive repair | Opt-in on supported build errors. | Hold skill text fixed and repeat with a larger set of naturally occurring failures. |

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

The [seven agent studies](../experiments/README.md) recorded **208 sessions** on overlapping tasks. The first used read-only answers. Later studies required actual edits, builds and repairs. These are small pilots on one model family. Do not add the percentages, infer billing from token totals or assume a change will transfer to your application. The experiment directories contain protocols, per-task results and replay commands. No model calls are needed to read or regenerate the saved reports.
