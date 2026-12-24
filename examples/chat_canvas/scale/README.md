# Spike 3.5 · measuring a desktop with 5–80 sessions

[Open the interactive results](results.html) or inspect [the raw measurements](results.jsonl).
For an offline compiler comparison, use the separate [matcher baseline](matcher/README.md).

Run from examples/chat_canvas on this Mac after building with ./run --claude.
The test opens one temporary native window per size. Do not type into the
benchmark window. It closes automatically.

```sh
python3 scale/measure.py > .build/scale.jsonl
~/.rvm/wrappers/default/ruby scale/report.rb .build/scale.jsonl > .build/scale.html
```

Each point is one fresh launch of the actual GPUI/WebKit desktop executable,
Ruby host, Herdr Core server and holder, one real PTY running /bin/cat per
session, and a group per five sessions. Each has a synthetic journal, a
brief, and a previously rendered StreamWeaver chart. One in five has an
open decision. No Claude models, MCP servers, real user transcripts or
external GEA queries are used. This measures the cost of managing the
sessions. It cannot predict total memory with 80 coding agents running.

1. Visit five sessions and confirm a rendered chart and attached terminal
   on each. Let the three-pane cache settle. Sample idle for eight seconds.
2. For ten seconds write one simulated status or completion event per
   session per second. Run 20 searches across the desktop (four mixed
   queries repeated five times). Timing runs from the JS search call through
   localhost, the RustyRuby matcher and building the results DOM. It excludes
   the next screen refresh. p95 is the 19th sorted measurement.
3. Visit every remaining tab. Confirm a rendered chart and mounted-frame
   count on each. Wait two seconds and measure five seconds of idle again.
   CPU during the walk is not measured, because the attached client PIDs
   change. The after-walk sample is a short retention check, not a leak test.

The macOS sampler uses libproc rusage_info_v2 and Mach timebase conversion.
Memory averages roughly five samples a second. Physical footprint is the sum
of each process's ri_phys_footprint. RSS can count shared pages multiple
times. CPU is elapsed user plus system time divided by wall time, with 100%
equal to one core. The host includes CPU of reaped matcher processes. The
sampler, event writer and WindowServer are excluded. Viewer includes the
native process and newly created WebKit processes sharing its resource
coalition. Host includes Ruby and its four live hc clients. Herdr includes
the server, holder and PTYs' stand-ins. This is a macOS-specific diagnostic
using a private coalition query, outside the production app.

One shared event subscription and at most three attached terminals replace
per-session monitoring and unlimited retained frames. Chart.js and Mermaid
now load on demand. Startup, long transcripts, render-worker bursts, power
and memory under extended use need separate tests. Process memory varies
with OS compression, WebKit caching and what else the Mac is doing.
