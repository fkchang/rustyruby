# Red Leader revisit: indexed query characters

[The previous experiment](README.md#character-iteration-revisit) streamed the
candidate field. The [matcher](../../hosted/match.rb) still built a String
for every letter of the query, for every candidate that failed the exact
substring check.

```ruby
letters = word.chars
# Inside the candidate loop, when matched < letters.length
if letters.fetch(matched) == letter
  matched += 1
end
```

The compiler now borrows ASCII bytes. For non-ASCII queries it packs Rust
`char` values into one vector. Both provide constant-time scalar indexing.
Comparing a checked fetch with a literal or borrowed String can use the
scalar directly. The comparison checks the whole other string, so "a"
cannot equal "ab". An escaping character still needs its own String.
An array that escapes, can change, or may outlive its source keeps the
normal representation. See [compiler checks](../../../../spec/verify_indexed_characters.rb).

## What changed in the timings?

The [standard revisit](indexed-revisit.json) passed the frozen 509-row
parity set and all workload checks. Its historical columns include the
previous streaming optimization. To isolate **only** the indexed change,
the [paired run](indexed-paired.json) alternated two release binaries built
from the same matcher on the same Mac. Both use the checkout at
[`5570895`](https://github.com/fkchang/rustyruby/commit/5570895c375bc006efc3ad17e9d84a34aead0dbd)
as their base. The compiler hashes identify the two builds.

Median milliseconds per process, including startup and I/O, in 12 rounds.
Brackets give the middle eight observations.

| Workload | Before | After |
| --- | ---: | ---: |
| 80 candidates, fuzzy | 3.95 [2.86–6.23] | 4.32 [3.09–6.14] |
| 80 long fields, short query misses | 4.33 [4.12–4.48] | 4.17 [3.91–4.57] |
| 80 candidates, 128 ASCII letters | 5.87 [4.84–7.00] | 4.17 [3.83–4.93] |
| 80 candidates, 128 Unicode scalars | 5.10 [4.67–5.90] | 4.37 [3.68–5.11] |
| 2,000 candidates, 128 ASCII letters | 24.22 [23.71–29.67] | 9.15 [7.74–10.13] |
| 2,000 candidates, 128 Unicode scalars | 24.04 [21.22–27.93] | 8.60 [7.78–9.33] |

The 2,000-candidate batches ran **2.65× faster for ASCII** and **2.80×
faster for Unicode**. These stress cases deliberately repeat long queries
to expose index construction costs. The 80-candidate ranges overlap. We
cannot claim a general improvement in interactive latency. The earlier 8×
gain belongs to the candidate scan and should not be multiplied by these ratios.

## How much memory did the index save?

Median peak RSS in MiB from eight alternating launches per binary, measured
separately with macOS `/usr/bin/time -l`. The raw byte counts are in
`peak_rss_bytes` in the paired report.

| Process and input | Before | After |
| --- | ---: | ---: |
| Matcher, 80 candidates, 128 ASCII letters | 1.48 | 1.30 |
| Standalone index, 262,144 ASCII scalars | 12.21 | 2.11 |
| Standalone index, 262,144 Unicode scalars | 17.31 | 4.58 |

The matcher samples overlap. The last two rows use a separate synthetic
program much larger than Jump's query limit. They show the storage cost
more clearly. RSS includes the input and process overhead.

## Repeat the comparison

Use the [paired instructions](README.md#character-iteration-revisit) with
the two compiler revisions and unchanged matcher. To reproduce the extra
inputs, replace `study.workloads.each` in that snippet with `inputs.each`
after constructing the inputs below. Run the standard revisit separately
to preserve its workload fingerprints.

```ruby
inputs = study.workloads
inputs["ascii_128"] = study.search("z" * 128)
inputs["unicode_128"] = study.search("茶" * 128)
inputs["batch_ascii"] = inputs["ascii_128"] * 25
inputs["batch_unicode"] = inputs["unicode_128"] * 25
inputs["batch_fuzzy"] = inputs["search_fuzzy"] * 25
```

For the standalone memory test, compile this Ruby with both compilers in
release mode. Pipe in one line of `"z" * 262144` or `"茶" * 262144`.
Check the length and last character against CRuby before comparing RSS.

```ruby
def inspect_word(text)
  letters = text.chars
  puts letters.length
  puts letters.fetch(letters.length - 1)
end
inspect_word(STDIN.gets.to_s.chomp)
```

[Memory management design note](../../../../docs/engineering/memory-management.md)
