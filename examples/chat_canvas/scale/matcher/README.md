# Red Leader matcher performance

The first [rustyruby-optimize](../../../../.agents/skills/rustyruby-optimize/SKILL.md)
study measures [the native matcher](../../hosted/match.rb) used by Jump and
History. It runs offline on synthetic data. No desktop, agent, PTY, journal
or account is needed.

[Read the optimization history](../../../../docs/engineering/ruby-to-rust-performance.md) for the Ruby and compiler changes behind these numbers.

## Revisit after a compiler change

From a RustyRuby checkout with Ruby 3.4+, Rust and Git history containing
[`b1a64e8`](https://github.com/fkchang/rustyruby/commit/b1a64e82c28f9a56bf9cb9aee4a4db3a7e3dcd47),
run the following. Use a fresh output path for each run.

```sh
ruby examples/chat_canvas/scale/matcher/run.rb /tmp/red-leader-revisit.json
```

The [runner](run.rb) builds two temporary binaries with the checkout's
`bin/rustyrb build --release`. The **original** is the matcher from that Git
commit. **Current** is the working copy. Both run against the same input,
including each process launch, stdin, stdout and completion. Compilation is
excluded. The script refuses to overwrite a report.

Read the columns in two directions.

- Compare original and current in the new run to measure the Ruby edits
  under today's compiler.
- Compare original to prior original to investigate compiler changes with
  fixed Ruby source. The prior current column says `changed` if the working
  copy no longer matches the recorded source. Compare compiler and emitted
  Rust hashes in the two reports. Repeat on the same host and toolchain
  before attributing small timing differences to code changes.

The runner checks stdout against the original CRuby program for both Ruby
sources and both native binaries. It requires successful exits and empty
stderr. It checks the native output on every timed run. The additional 509
rows cover empty fields, repeated terms, Unicode, multi-word searches and
seeded randomized inputs. Fixture or output drift stops a comparison.
If behavior intentionally changes, version the study and keep this baseline.

## What changed

[Jump](../../hosted/jump.rb) starts one matcher for a topic request of up
to 80 terms. It sends multiple candidates to one process for a search.
The original `topics` counted occurrences by rescanning the words inside
a loop. `words.tally` builds the counts once. Walking the original list
still prefers repeated words in first-seen order, followed by unique words,
up to four tags. The second change returns −1 as soon as any query word
fails. Remaining words cannot make that candidate match.

[Baseline and raw samples](baseline.json) on an Apple M3 Pro with Ruby
3.4.10 and rustc 1.92.0. Each row is the median elapsed milliseconds for
one process over 12 alternating rounds after a parity run. The original
and edited sources were measured together. The checkout revision is the
parent of the change. Source hashes identify the exact variants.

| Workload | Original ms | Edited ms |
| --- | ---: | ---: |
| One topic request, 8 distinct terms | 2.338 | 2.306 |
| One topic request, 80 distinct terms | 2.921 | 2.288 |
| One topic request, 80 terms from 10 words | 2.326 | 2.347 |
| 250 requests together, 8 distinct terms | 6.140 | 3.618 |
| 250 requests together, 80 distinct terms | 208.824 | 10.102 |
| 250 requests together, 80 terms from 10 words | 15.292 | 6.792 |
| 80 candidates, exact | 2.664 | 2.621 |
| 80 candidates, fuzzy | 2.994 | 3.076 |
| 80 candidates, first word misses | 3.376 | 2.791 |
| 80 candidates, first word misses, 4,096 characters each | 69.536 | 39.090 |

The largest ratio (20.7×) is a batch stress case. In the single 80-distinct
case, the middle eight observations ranged from 2.83–3.17 ms before and
2.17–2.52 ms after. The short and repeated single requests, exact matches
and fuzzy matches have overlapping ranges. This study does not measure
host ranking, UI latency, heap usage or end-to-end desktop performance.

## Character iteration revisit

The [compiler revisit](character-revisit.json) repeats the original protocol
with both Ruby sources. For the **current** matcher, the 80-candidate
long-field miss fell from 39.090 ms in the saved baseline to 5.337 ms.
The baseline file and matcher source are unchanged.

For a tighter comparison, the [paired run](character-paired.json) alternates
the two compiler builds on the **same** current Ruby file. Both reports
identify the checkout parent `c3ac2bd`. The compiler hashes distinguish
the working copy from that parent. Each binary was built once with
`rustyrb build --release`. After checking both outputs against CRuby, the
study ran 12 rounds per workload on the same Mac. The figures include
process startup. Brackets show the middle eight observations in milliseconds.

| 80 candidates | Before | After |
| --- | ---: | ---: |
| Exact | 2.73 [2.38–2.85] | 2.43 [2.37–2.49] |
| Fuzzy | 3.86 [3.33–5.44] | 3.57 [2.93–4.79] |
| First word misses | 3.50 [3.28–3.88] | 2.97 [2.87–4.10] |
| First word misses, 4,096 characters each | 39.05 [38.21–40.04] | 4.86 [4.54–5.05] |

The long-field miss was **8.0× faster**. Median peak resident memory for
that case fell from 3.76 to 1.34 MiB across four separate launches per build
using `/usr/bin/time -l`. These are process measurements. The shorter cases
overlap and do not establish a speedup. Topic extraction does not exercise
the character loop.

To repeat the paired comparison, build the same matcher with both compilers
to distinct absolute paths. Pass the old and new paths to this snippet from
the checkout root with `ruby -r ./examples/chat_canvas/scale/matcher/run - OLD NEW`.

```ruby
study = MatcherStudy
bins = { "before" => ARGV.fetch(0), "after" => ARGV.fetch(1) }
study.workloads.each do |name, input|
  expected = study.run(RbConfig.ruby, study::SOURCE, input: input)
  bins.each_value { |path| study.elapsed(path, input, expected) }
  row = study.measure(input, bins, expected)
  p [name, bins.keys.map { |key| study.median_ms(row, key) }]
end
```

## Indexed query revisit

The [indexed character study](indexed.md) keeps the Ruby fixed again.
It targets the query array used by `letters.fetch(matched)`. The earlier
8× result concerned streaming the candidate field. The new gains are
clearest with long query words and many candidates.

## Ownership and escape spike

[Compare three builds of the unchanged matcher](../../../../experiments/ownership/escape/README.md).
An experimental compiler borrows split fields and keeps nonescaping
collections local. Most of the topic batch improvement appeared before
enabling cross-method analysis.

## Shipping local analysis

The [production revisit](local-ownership.md) repeats the comparison with
the local optimizations enabled by default. Cross-method analysis remains
in the experiment.

## What to look at next

- Measure how much time repeated query splitting costs before changing
  the matcher protocol. Keep process startup in single-request measurements.
- The generated code contains more textual `.clone()` sites after adding
  the hash runtime (3 to 11), while the costly repeated scan disappeared.
  Static counts include helpers and say little about executed allocations.
- The [standalone turn reader](../../turn.rb) is separate from hosted Jump.
  A preliminary synthetic probe found that numeric message text (`42`)
  printed under CRuby but failed natively. Decide how to handle malformed
  events before optimizing that reader. Test progress before EOF separately
  from final reply latency. It is outside the matcher measurements.
