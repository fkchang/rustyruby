# Which edits benefit from checking before building?

The [Ruby check and source selection commands](../../docs/compiler-guide.md#check-an-edit-before-building)
were measured at `d321cea` with Ruby 3.4.10 and Rust 1.92.0 on Apple
Silicon macOS. [Raw milliseconds and source hash](results.json) ·
[Replay script](run.rb).

## Results

Medians in milliseconds over five measured rounds per command. Each command
starts a fresh Ruby process. A successful build includes the default native
compilation and link, with no execution. The two error cases must fail with
the same expected diagnostic for all three commands.

| Entry or edit | check | emit | build |
| --- | ---: | ---: | ---: |
| [Method index](../map_build/index/main.rb) | 129 | 125 | 271 |
| [Red Leader search](../../examples/chat_canvas/hosted/match.rb) | 128 | 133 | 312 |
| Index with untyped empty caller list | 126 | 125 | 127 |
| Search with unsupported two-argument slice | 123 | 122 | 123 |

The error cases reproduce two failure patterns from the [agent build
study](../map_build/README.md) using small edits to working applications.
Their timing ranges overlap. All three paths reject those edits before
starting rustc. For valid code, `check` avoided a native build and took
about the same time as discarding `emit` output. This is a useful command
for feedback during edits. Calling it immediately before every build would
repeat work.

The running watcher took **63 ms** median (53–67 ms) to report ten
alternating invalid and valid saves of the index. The timer starts at the
atomic rename and ends when the JSON report arrives. Each edit follows
the previous report immediately, so the measurement includes almost a full
50 ms polling interval. Startup is excluded. The watcher retains syntax
trees and repeats Ruby analysis for affected entries. This does not measure
individual method invalidation or how well polling scales to large repositories.

A three-entry native suite took **987 ms** median (939–1,039 ms). Selecting
the one spec that loads `rules.rb` took **463 ms** (411–562 ms), about
53% less time. The suite includes the team example, the score rules spec
and a synthetic threshold test. The selected command discovers all three
entries and builds and runs one. The full command covers all three.
No previous test results are reused. This is a latency comparison of
different scopes, with no claim that the reduced run replaces the full suite.

## Replay

The original empty-array case now compiles. To revisit the recorded numbers
use the historical revision named above. On current main the runner uses an
incompatible Integer array for the negative control and expects the updated
string slice diagnostic. Keep new receipts separate.

From a checkout with Ruby 3.4+, Rust and a linker, choose a new receipt path.

```sh
export CARGO_BUILD_JOBS=2 LC_ALL=en_US.UTF-8
ruby spec/verify_check.rb
ruby experiments/fast_feedback/run.rb > /tmp/rustyruby-feedback-replay.json
```

The script uses temporary source copies and binaries, warms each command
once and reverses the order on alternating rounds. The receipt records
the checkout revision and a digest of the Ruby compiler, CLI, runner and
two program sources. Compare timings on the same machine and check the
individual samples before drawing conclusions. This study measures local
command latency. It measures neither model usage nor end-to-end agent time.
