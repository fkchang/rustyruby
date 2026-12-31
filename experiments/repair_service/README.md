# Can an agent get a repair and recheck without starting another compiler?

Yes, for the tested score-report edit. The on-demand service took **4.52 ms**
median for a warm repair cycle. The watcher took **115.76 ms** and two
one-shot checks took **271.49 ms**. The service's first request took
134 ms including startup, so keep the process open across edits.

| Interface | Minimum ms | Median ms | Maximum ms |
| --- | ---: | ---: | ---: |
| Two `check --json` processes | 259.11 | 271.49 | 312.30 |
| `check --watch --json` | 107.45 | 115.76 | 122.91 |
| `serve` | 4.11 | 4.52 | 5.55 |

[Raw samples](results.json) · [Benchmark](run.rb) · [Protocol](../../docs/compiler-guide.md#keep-a-compiler-session-open)

## What ran

The benchmark copies the [score report](../../examples/score_report) into
a temporary directory. Each cycle atomically saves an unsupported ASCII
case conversion in `rules.rb`, gets the error from checking `list.rb`,
verifies the file hash and original text, applies the suggested edit to
the copy and waits for a passing recheck. The client verifies the exact
resulting source. The compiler never writes the edit. After timing, the
script checks the repaired program against expected output under CRuby
and the native executable.

Seven cycles per interface after one warm-up, in fixed groups on Apple
Silicon macOS. Startup for each persistent interface is recorded separately.
Seven full map requests after the final service cycle reused the check
and took 0.135 ms median, timed separately. The watch client saves the next
edit immediately after a report. That often incurs almost the full 50 ms
polling delay twice. The service receives an explicit request at each save.
The comparison includes process startup for one-shot checks and polling
for the watcher. It does not isolate compiler CPU time.

This small workload measures local feedback latency, not model latency,
agent token savings, native build time or production-scale incremental
checking. The seven edit fixtures in the [focused tests](../../spec/verify_compiler_service.rb)
also exercise UTF-8, CRLF, name collisions, required files and negative cases.

## Replay

From the checkout root with Ruby 3.4+, Rust and a linker, use a fresh
path for the receipt.

```sh
export LC_ALL=en_US.UTF-8 CARGO_BUILD_JOBS=2
ruby spec/verify_compiler_service.rb
ruby experiments/repair_service/run.rb > /tmp/rr-repair-replay.json
```
