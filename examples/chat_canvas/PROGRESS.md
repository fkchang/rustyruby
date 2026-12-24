# Ruby to RustyRuby progress

**Working principle, December 22, 2026** — Prototype in Ruby. Sometimes ship
the Ruby version. Once real use settles the behavior, move a stable part to
RustyRuby when there is a specific benefit to prove.

Red Leader is the first case study. Reusing Herdr, WebKit, libghostty-vt and
StreamWeaver let us test a real workflow before building a terminal or a UI
toolkit. Keep those dependencies while they serve the application. A useful
result can be a decision to keep the Ruby implementation.

## Session lifecycle spike

Extended the existing [RustyRuby matcher](hosted/match.rb) to choose up to
four topic tags, preferring repeated words. [Ruby](hosted/jump.rb) bounds
the input to 80 terms, handles file and journal access, and calls the same
native program for fuzzy History searches. No new background process.
The [lifecycle policy](hosted/history.rb) stays in Ruby while we test it.
Measure close latency and search cost with a large archive before claiming
a performance gain or moving more of the policy.

## Matcher baseline

The [matcher study](scale/matcher/README.md) measures topic extraction
and search with the original and edited Ruby under the same compiler.
Use its replay command when the compiler changes. The desktop measurements
below cover a different workload.

## Current architecture

Baseline at RustyRuby commit `4cf35d8`. Follow the links to see what is
authored, what is compiled and what actually runs.

| Responsibility | Running today | Evidence or next question |
| --- | --- | --- |
| Desktop window | RustyRuby declaration compiled to Rust with a handwritten GPUI and AppKit/WebKit adapter | [Declaration](app.rb), [conversion](build.rb), [window](window.rs), [WebKit](webkit/canvas.m). The declaration alone does not measure the implementation cost. |
| Jump | RustyRuby compiles fuzzy scoring. Ruby assembles and ranks the candidates. | [Scorer](hosted/match.rb), [caller](hosted/jump.rb). Count subprocess startup in latency. |
| Standalone Codex chat | RustyRuby compiles the structured turn reader | [Reader](turn.rb), [parity tests](test.rb). Hosted Codex tabs use the [CLI adapter](hosted/codex.rb). |
| Terminal processes | Herdr Core owns the PTYs. Ruby connects to them. A native view draws the terminal with libghostty-vt. | [Transport](hosted/stream.rb), [page side](hosted/terminal.js), [native view](webkit/terminal.m). See the [remaining measurements](ROADMAP.md#terminal-rendering-experiment). |
| Workspace and Session Tabs | CRuby maintains the journal, decisions and desktop state. JavaScript displays them. | [Decisions](hosted/decisions.rb), [index](hosted/index.rb), [desktop](hosted/desk.rb). A replay fixture can test a future port. |
| Working Canvas | A short-lived CRuby process evaluates StreamWeaver, then the host filters the output for WebKit. | [Worker](render_ui.rb), [sandbox](isolate.rb), [filter](renderer.rb). Keep this path for now. |
| Context | The host teaches panel use. Jump accepts optional guidance and the Cultiv review reads session evidence. | [Guide](hosted/canvas-guide.md), [guidance](hosted/guidance.md), [review](hosted/gea.rb). A common provider interface is deferred. |

## Measurements to preserve

The [Spike 3.5 measurements](scale/results.jsonl) predate the current build.
They used real PTYs running `cat`, synthetic journals and up to three mounted
panes. CPU is a percentage of one core. The [method](scale/README.md)
defines which processes are included and how Jump is timed.

| Sessions | Idle viewer MiB | Idle total MiB | Idle CPU | Active CPU | Jump p95 |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 5 | 224.39 | 281.09 | 4.21% | 16.34% | 21 ms |
| 20 | 224.31 | 297.79 | 3.11% | 10.89% | 16 ms |
| 80 | 224.39 | 370.69 | 5.87% | 18.49% | 34 ms |

A separate Mac sample on December 22 measured 217.8 MiB for the native
viewer (60.6), WebKit (100.2), Ruby host (53.3) and two Herdr clients (3.7).
It excluded the Herdr server and agents. This one sample cannot isolate the
cost of xterm.js, which the app used then, or predict the savings from replacing Ruby. We have no
equivalent Ruby, Python or TypeScript application comparison.

## Next experiments, when a real use case calls for them

### Share one Cultiv decision across desktop and phone

Resume the [context design](direction.rb) with a single question:
**Which session can I safely put away?** The prior review surfaced 12
candidates. Seven had later activity, leaving five to review. Treat those
numbers as one historical case. Do not hardcode them into the rule.

1. Start with the existing [GEA review](hosted/gea.rb). Separate the pure
   decision from fetching data, identifying a caller and drawing the view.
   Keep the existing CLI and evidence sources authoritative. Do not infer
   a decision from age alone.
2. Prototype a read-only Ruby provider that accepts the caller's question,
   session identity and relevant constraints. Return a recommendation,
   evidence and freshness, or explicitly report insufficient evidence.
   Leave the provider off for ordinary chat. The context inspector should
   show what was requested, supplied or omitted. No session closes automatically.
3. Have the Mac panel and a phone browser call the same logic. Show the
   evidence differently for each screen. A shared service is enough to
   prove this before compiling anything for Android.
4. Freeze representative inputs, including stale evidence, changed PID,
   pending handback and work after acknowledgement. Compare CRuby and
   compiled results on every case. Pilot the compiled rule behind the same
   interface. Keep Cultiv optional and test the workspace with it disabled.
5. Revisit native Android if a real phone workflow benefits from offline
   use or local interaction. Compare with the browser on the same task.

The separate `codex/realnative-prototype` branch at `2378d6a` records an
Android API 34 emulator run with counter, task search, validation and an
edit surviving cold launch. Only the increment rule was RustyRuby compiler
output. The rest included templates and generated platform code. No phone
or iOS run was recorded. Retrieve its notes from the original local clone
with `git show 2378d6a:experiments/realnative/README.md`.

### Can Ruby drive a native canvas dynamically?

**Deferred.** Separate changing a view at runtime from evaluating new Ruby
source at runtime. A compiled renderer can draw a variable number of rows
from data. The [current compiler](../../docs/differences-from-ruby.md)
accepts a statically checked subset. Arbitrary new StreamWeaver Ruby still
needs an evaluator or a separate compilation step.

For a small test, let the existing isolated Ruby worker emit a view
description for one interactive example. Have GPUI render it and send a
typed selection event back. Change the layout and data twice without
rebuilding the host. Check keyboard focus, state retention, invalid input,
render latency and memory against the existing WebKit version. Keep
StreamWeaver available for unsupported components. Record how much
expressiveness the experiment loses and how much adapter code it adds.

## How to update this record

When a relevant spike or port lands, update the architecture row and append
a dated entry below. Keep raw measurements with the experiment. Record the
commit, build profile, machine, workload and process boundary. Run both
implementations on the same inputs. Compare behavior first, then measure
the relevant cost. Include authored wrappers, templates and adapters in
source-token counts, identify the tokenizer and list generated code separately.
For context experiments also measure prompt tokens and whether the extra
evidence changed the decision. A smaller source file alone proves little.

| Date | Change and evidence | Decision | Still unknown |
| --- | --- | --- | --- |
| 2026-12-22 | [Three RustyRuby build targets](build.rb), [session benchmark](scale/README.md), and working multi-agent desktop | Keep the hybrid application and StreamWeaver. Use the current behavior as the reference. | Comparative startup, latency, CPU, memory and maintenance cost of a port. |
