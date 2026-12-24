# Herdr terminal comparison on Apple Silicon

[Explore the measurements](results/index.html) · [Build and replay](README.md)

## Decision

Keep the reusable GPUI adapter as a separate experiment. Prefer PR #6 for
Red Leader once the batching slowdown is fixed. At 80 sessions WebGL
cut redraw CPU by about a third and scrolling CPU by more than half
versus main while processing about 12 times as much bulk output each
second. It also added 113 MiB after filling history and 60 ms to the
median first visit. Keep the GPU toggle.

The GPUI terminal moved bulk data about 4.7 times as fast as PR #6 and
opened a new pane quickly. The web renderer had shorter echo latency.
Native redraws varied from 30 to 56 fps in completed 80-session trials.
A GPUI window containing the actual panels and workspace is the next
useful comparison before considering a switch.

### 80 live PTYs, median of three completed trials

| Metric | Main | PR #6 | GPUI terminal |
|---|---:|---:|---:|
| After visiting all, MiB | 658 | 523 | 258 |
| After active history fill, MiB | 689 | 802 | 453 |
| Idle CPU, % | 8.1 | 6.9 | 1.6 |
| Spinner CPU, % | 20.9 | 17.4 | 18.9 |
| Redraw CPU, % | 81.0 | 53.1 | 42.1 |
| Redraw fps | 49.6 | 56.7 | 42.8 |
| Scroll CPU, % | 46.5 | 20.8 | 39.9 |
| Scroll fps | 59.5 | 56.0 | 58.8 |
| Bulk MB/s | 0.9 | 10.8 | 50.7 |
| Echo to render, ms | 9.0 | 3.0 | 11.6 |
| Visit a new tab, ms | 82 | 142 | 33 |

### Scaling with the number of open sessions

| Sessions | Main MiB with history | PR #6 MiB with history | GPUI MiB with history |
|---:|---:|---:|---:|
| 5 | 502 | 601 | 241 |
| 8 | 526 | 650 | 323 |
| 20 | 564 | 697 | 359 |
| 40 | 591 | 741 | 399 |
| 80 | 689 | 802 | 453 |

At eight sessions the main and WebGL redraw rates were about 45 and
55 fps. Scott observed 3 and 60. The full-screen generator here writes
each update as one block. It cannot reproduce an unknown program's write
fragmentation. The memory deltas are more useful than absolute
comparisons across the two machines.

### Checks beyond the main table

* [WebGL close sweep](results/reclaim.json), one fresh workspace of 80 PTYs.
  Viewer, WebKit helpers and Ruby controller only, excluding hc and PTYs.
  The median was 288 MiB with three tabs visited and 372 MiB after visiting
  all 80. Three remained mounted. After closing the workspace, zero frames
  remained mounted, 80 History entries were recorded and the same processes
  measured 325 MiB. The 37 MiB difference from the initial sample needs
  repeated cycles to distinguish caching from a leak. Two stale pane
  requests returned 404 during teardown.
* [Fragmentation](results/fragments.jsonl). PR #6 inherited the repeated
  full-buffer scans in [TerminalStream#gather](https://github.com/fkchang/rustyruby/blob/fc1987e6186de5a05d48990c400c6916a285df0d/examples/chat_canvas/hosted/stream.rb#L75-L85).
  For the same 256 KiB with no synchronization markers, one piece took
  1.4 ms, 256 pieces took 177 ms and 4,096 pieces took 2,992 ms. These
  are medians of three isolated calls, not end-to-end times. Scan only
  new bytes with enough overlap to detect a split marker, retain the
  latest synchronization state and use one deadline for the whole batch.
  Test markers split across boundaries, short writes and missing endings.
* Two of five GPUI attempts at 80 sessions timed out. The first waited
  for the last scroll marker and the third for the first echo after
  scrolling. Three completed, including two retries with additional
  timeout diagnostics. The earlier failures do not distinguish missed
  paints, occlusion or missing output. Count them as a reliability risk.
* One five-session WebGL spinner lasted 64 seconds instead of two and
  one eight-session main redraw took nearly 11 seconds. Completed outliers
  remain in the samples. The medians reduce their effect. Clock time and
  desktop activity were uncontrolled. The series driver was edited while
  running and reported a shell parse error after the last main trial. All
  saved trials were validated and the corrected driver was rerun against
  the saved results.

## How to interpret this experiment

The question is whether it is worth replacing the terminal in Red Leader.
The baseline and WebGL trials use Red Leader. The GPUI trials test the
feasibility of a reusable terminal pane over a direct, framed Herdr
connection. The native window has no workspace chrome, WebKit or side
panels. Do not subtract its memory from the WebGL totals to forecast
savings in a complete native workspace.

Scott's [PR #6](https://github.com/fkchang/rustyruby/pull/6) gives results
and workload names. Its timing driver was unavailable. These measurements
use our own driver on an Apple M3 Pro with 36 GiB, macOS 14.6.1,
Ruby 3.3.5 for the host, Ruby 3.4.10 for compilation, Rust 1.100.1
and hc 0.1.23. Scott used an M1 Pro. The different rendering callbacks,
host machine, redraw pattern, history population and process accounting
make the numbers unsuitable for direct comparison with Scott's table.

* **Main** uses the sources at 5570895, with xterm.js 6.0.0 and the DOM
  renderer. **PR #6** uses fc1987e including the WebGL add-on 0.19.0.
  Both used the same previously built GPUI/WebKit viewer. The shell source
  was identical at the three revisions. A test-only server adds a measurement
  hook, fixes the terminal size and runs the normal Desk and session pages.
  The script checks the WebGL add-on on every visit and at the end.
* **GPUI** uses gpui-kit 0.13.0, gpui-terminal bcdf048 and Alacritty. Builds
  use Red Leader's development profile with debug info off. For the native
  spike, gpui-terminal, alacritty_terminal and vte use optimization level 3.
  The UI entry is compiled by RustyRuby. The transport and probe are Rust.
  The reusable library does not depend on the benchmark driver.
* All three use a new isolated Herdr server per run with 5, 8, 20, 40 or
  80 independent PTYs. Each runs the same [small producer](bench/feed.c).
  No Claude, Codex, network model calls, real projects or user histories.
  One tab receives output at a time. There are three mounted views at the
  start of measurements. This tests a large fleet with one active terminal.
  It does not estimate memory or CPU for 80 simultaneous model processes.
* The comparison includes no generated charts in the side panel. It
  measures neither chart rendering nor any changes to the RustyRuby compiler.

## Protocol

The fixture sends distinct markers so that counting a display timer alone
cannot generate high frame rates. The common grid is 80 columns by 32 rows,
Menlo 13. Pixel area and window dimensions differ. Each window visits every
session and waits for a response from its PTY. The visit metric excludes
the first tab. In WebKit it ends when a marker reaches the buffer; in GPUI
it ends when the observer sees it in the paint callback. Both poll at 8 ms.
A cold visit includes mounting, attaching and waiting for a round trip.

After 600 ms settling time the fixture runs the following workloads:

1. Idle for two seconds.
2. A counter updating six cells at 12 Hz for two seconds.
3. 120 colored near-full-screen updates paced at 60 Hz, with one producer
   write per frame. Herdr may fragment or combine writes.
4. Send 5,000 80-byte lines to the active session. Settle 600 ms, then
   sample memory for one second. This does not fill every hidden buffer.
5. Scroll through 360 history lines in 120 three-line steps over two seconds.
   The web driver uses scrollLines. GPUI dispatches scroll events to the view.
6. Send 20 single-byte requests at the input boundary, waiting for each
   echoed sequence number to reach the render callback. Take the median
   per trial. This excludes physical keyboard processing and final screen
   presentation. Neither probe measures hardware key-to-photon latency.
7. Send 4,096,000 bytes in 8,000-byte blocks and wait for the end marker
   to render. Report decimal MB/s including PTY and transport costs.

Frames count distinct top-left markers at xterm's onRender callback or
at the GPUI host's paint probe. A terminal that skips intermediate states
gets credit only for the changes observed. The GPUI probe observes the
child and invalidates its own parent to record a paint. That extra work
and GPUI scheduling may affect its frame rate. The observed rate is not
a ceiling for the underlying library.

## Accounting

The [Python controller](bench/compare.py) uses the same macOS libproc
helper as Red Leader's scale tests. It tracks the viewer and newly spawned
WebKit helpers in its resource coalition, Ruby host and connection clients,
and Herdr server, holders and producers. GPUI's Ruby process is a fixture
controller only. CPU is summed process CPU over elapsed wall time, as a
percentage of one logical core. It excludes the Python sampler, WindowServer
and GPU hardware utilization. The WebKit GPU process's CPU is included.
Higher CPU can reflect completing more frames.

Memory is physical footprint in MiB, sampled about ten times per second.
For idle and history, the total is the sum of per-group medians within
the window. Other raw memory fields are phase-boundary snapshots.
Graphics-backed memory fluctuates substantially. The report shows the
median and min–max of three completed trials, with individual readings in
[main](results/main.jsonl), [PR #6](results/webgl.jsonl) and
[GPUI](results/gpui.jsonl). Trials ran sequentially on a shared desktop,
not a controlled lab. The initial WebGL pass ran first, followed by native
and main. Later passes alternated implementations in groups of five sizes.
Some development work overlapped the early trials.
