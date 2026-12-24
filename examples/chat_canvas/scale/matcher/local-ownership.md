# Red Leader revisited with local ownership analysis

**Two runs, same Ruby.** For 250 topic requests containing 80 distinct
words each, the new compiler was **1.85× faster** in the first run and
**2.07× faster** in the repeat. A normal single topic request showed no
clear change. This is a matcher throughput result. We did not time the
desktop, journal access or ranking in the host.

## What the compiler learned

The [spike](../../../../experiments/ownership/escape/README.md) suggested
that most of the gain was available without inspecting other methods.
In [topics](../../hosted/match.rb#L37) three local decisions work together.

| Ruby | Before | Now |
| --- | --- | --- |
| `words = field.split(" ")` | Copy the field and allocate a String per word | Keep slices into the stable input |
| `counts = words.tally` | Clone the word list and build a shared ordered hash | Count borrowed keys in a local HashMap using checked increments |
| `tags << word` | Share an array through reference counting and dynamic borrow checks | Append owned copies of selected tags to an ordinary Vec |

The two loops still walk the original words. No one iterates over the
counts hash, so hash order cannot affect which tags win. Calling
`counts.keys` would make the order visible and keep the ordered hash.
Returning or aliasing the tag buffer would also keep its normal storage.

The compiler can also borrow query words in `cost`. In contrast, the
input fields in `match_lines` cross helper boundaries. They retain the
original representation. Cross-method summaries remain experimental.

Inspect the [local use analysis](../../../../lib/rustyruby/local_ownership.rb)
and [Rust emission](../../../../lib/rustyruby/app_local_ownership.rb), or
run `bin/rustyrb explain examples/chat_canvas/hosted/match.rb:39`. The tally
now contains `counts.entry(word).or_insert(0_i64)`. The entire matcher
went from 11 textual `.clone()` sites to zero. That count includes runtime
helpers and cannot tell us how many allocations actually occurred.

## Results

The [standard revisit](local-revisit.json) verified the original and current
matcher against CRuby, including the saved 509-case parity set. Its historical
comparison includes earlier compiler changes. To isolate this pass we also
alternated old and new release binaries built from the identical **current**
matcher. The compiler before the change was
[`f8833f7`](https://github.com/fkchang/rustyruby/commit/f8833f7969809f3a8c4b5b055091e5faf4466371).
The new compiler was measured from that checkout with the patch applied.
Both reports record the source, compiler and emitted Rust hashes.

Median milliseconds per fresh process over 12 alternating rounds, including
startup and I/O. The [first run](local-paired-first.json) had substantial
timing variation. The [repeat](local-paired.json) used the same binaries.
Brackets show the middle eight repeat samples in milliseconds.

| Workload | First, before → after | Repeat before | Repeat after |
| --- | ---: | ---: | ---: |
| One request, 80 distinct words | 2.96 → 2.93 | 2.46 [2.29–2.57] | 2.52 [2.39–2.71] |
| 250 requests, 80 distinct words each | 11.26 → 6.10 | 9.54 [9.27–9.71] | 4.62 [4.50–4.77] |
| 250 requests, 80 terms from 10 words each | 10.39 → 6.00 | 6.67 [6.27–6.95] | 3.80 [3.53–4.22] |
| 509 mixed rows | 9.11 → 6.76 | 6.96 [6.65–7.32] | 4.78 [4.52–4.99] |
| 80 fuzzy candidates | 4.35 → 4.04 | 2.63 [2.53–2.96] | 2.59 [2.43–2.93] |
| 80 long candidates, first word misses | 5.09 → 6.07 | 4.61 [4.32–5.38] | 4.73 [4.34–5.08] |

The middle ranges overlap for the normal searches, including the slower
long-field medians. Peak resident memory for the distinct-word batch
also overlapped. Eight alternating launches per build with macOS
`/usr/bin/time -l` gave medians of 1.74 → 1.28 MiB and 1.20 → 1.16 MiB.
There is no reliable process-memory win in these samples.

## Reproduce

Use the [revisit command](README.md#revisit-after-a-compiler-change)
for the saved protocol and the [paired comparison](README.md#character-iteration-revisit)
for the compiler change. For the additional rows use `inputs.each` in
the paired snippet after defining these synthetic inputs.

```ruby
inputs = study.workloads.merge(
  "mixed" => study.parity_cases,
  "many_fuzzy" => study.search("rpt vrfy") * 25,
  "many_exact" => study.search("report studio") * 25,
  "many_long_exact" => study.search("report", width: study::FIELD_LIMIT) * 25
)
```

Run `ruby spec/verify_local_ownership.rb` for the CRuby comparison and
escape cases. The original baseline and prototype reports remain intact.
