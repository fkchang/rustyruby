# Where did the time go when we compiled Ruby to Rust?

How much does it cost to preserve Ruby behavior in generated Rust? We
started by asking whether more type information would help. Then we found
a line that copied 4 KiB just to answer a yes-or-no question.

**The most useful question turned out to be who needs to keep the value.**
The compiler already knew it was a String. Once it could see that the
caller only needed a Boolean, it could leave the String in the hash.

## 1. Test the type hypothesis

We wrote [five Ruby methods](../../experiments/ownership/kernels.rb),
added inline RBS signatures and compiled them again with the comments
removed. All five signatures matched inference. The two versions produced
byte-identical Rust. Integer addition already took two `i64` values and
array summation already borrowed a slice.

The annotations still earn their keep. Given a first call of `total([])`,
the compiler needs to know what the empty array will contain.

```ruby
# @rbs (Array[Integer]) -> Integer
# @rustyruby borrow: values
def total(values)
  values.sum
end

puts total([])
```

The first comment supplies the missing type. The second asks the compiler
to verify read-only use. Remove the second comment and this method still
takes a borrowed slice. Try the [contracts lesson](../tutorials/contracts.md)
to see what happens when the code contradicts either declaration.

## 2. Find the copies

```ruby
def present(table, key)
  !table.fetch(key, "").empty?
end
```

The original implementation cloned the stored String on a hit. The revised
implementation borrows the entry for the duration of `empty?`. Returning
the String itself would require a different lifetime decision.

A second opportunity came from a histogram. The method created an integer
hash, updated counts and returned one count. Nobody could observe the
table's identity or insertion order. That allowed an ordinary local Rust
`HashMap` and one entry lookup for the increment. Introducing an alias
makes the compiler keep shared storage.

[Commit `e9bf072`](https://github.com/fkchang/rustyruby/commit/e9bf0729f727159fd073aa3c358fcd214d9de272)
contains the compiler changes, contract checks and benchmark. These are
median nanoseconds per call from the [before](../../experiments/ownership/repeat.csv)
and [after](../../experiments/ownership/optimized.csv) runs. The last column
is the handwritten Rust measured alongside the new compiler output.

| Operation | Before | After | Handwritten Rust |
| --- | ---: | ---: | ---: |
| Check a literal prefix | 17.38 | 1.27 | 1.30 |
| Check a 16-byte hash value | 29.74 | 9.04 | 7.85 |
| Check a 4 KiB hash value | 92.94 | 8.99 | 7.80 |
| Count 1,024 items in 16 buckets | 19,119 | 7,552 | 7,543 |

Notice how little the two lookup times differ after the change. Increasing
the size of the stored value no longer requires copying more bytes. The
[ownership study](../../experiments/ownership/README.md) also preserves the
handwritten intermediate experiments that helped isolate that cost.

## 3. Check what concurrent callers can observe

A deployment replay occasionally failed to find a worker's start message.
We reproduced the failure by pausing both workers between printing their
message and printing its newline. Both workers ran. The output looked like
this instead of two separate lines.

```text
Starting billingStarting marketing

```

The original failure log did not retain stdout, so the reproduction
establishes a failure mechanism without proving the cause of that first run.

- [`ad0a662`](https://github.com/fkchang/rustyruby/commit/ad0a662baf4cc677fd2a7aaf8d29d056a4dddf6a)
  kept the message and newline together and made replay failures report
  the runtime and captured output.
- [`b1a64e8`](https://github.com/fkchang/rustyruby/commit/b1a64e82c28f9a56bf9cb9aee4a4db3a7e3dcd47)
  extended that guarantee to whole output calls. It also released stdin
  before running a block, so a nested read could proceed, and added
  diagnostics for values that cannot cross worker boundaries.

The two bugs called for opposite changes to lock duration. Keep a complete
write together. Release the input lock before handing control to Ruby.
The [concurrency review](../compiler-guide.md#concurrency-review) records
the regression tests and the [file guidance](../differences-from-ruby.md#parallel-workers-and-shared-files)
explains why competing file writers still need coordination.

## 4. Change the Ruby first

Red Leader's Jump and History features use a [small native matcher](../../examples/chat_canvas/hosted/match.rb).
The Ruby host prepares the input and ranks results. We could time a whole
matcher process, including startup, without opening the desktop or reading
anyone's session history.

[Commit `c3ac2bd`](https://github.com/fkchang/rustyruby/commit/c3ac2bdf2f1e251feea63394e415b973a8da1b07)
introduced the [optimization skill](../../.agents/skills/rustyruby-optimize/SKILL.md),
the saved baseline and two changes to the Ruby. Topic extraction used to
run `words.count { |candidate| candidate == word }` inside a loop. Computing
`counts = words.tally` once lets each iteration use `counts.fetch(word)`.
Walking the original words still gives repeated terms priority in first-seen
order. Search also stops as soon as one required word fails to match.

[Same compiler, different Ruby](../../examples/chat_canvas/scale/matcher/baseline.json)

| Work sent to one matcher process | Original Ruby | Revised Ruby |
| --- | ---: | ---: |
| One topic request with 80 distinct words | 2.921 ms | 2.288 ms |
| 250 of those requests in one batch | 208.824 ms | 10.102 ms |
| First word misses across 80 long candidates | 69.536 ms | 39.090 ms |

The batch improved **20.7×**, but the [host](../../examples/chat_canvas/hosted/jump.rb)
normally launches a process for one topic request. That call saved about
0.63 ms. Both numbers describe the same edit. Only one describes that
user-facing call boundary.

## 5. Keep the Ruby fixed and change the compiler

The next clue was in `word_cost`. Fuzzy matching scans a candidate from
left to right but looks up letters in the query by index.

```ruby
  letters = word.chars
  matched = 0
  gaps = 0
  field.chars.each do |letter|
    if matched < letters.length
      if letters.fetch(matched) == letter
        matched += 1
      elsif matched > 0
        gaps += 1
      end
    end
  end
```

Both expressions used to allocate a vector of one-character Strings.
The candidate only needs one character at a time. The query still needs
random access. [Commit `4c394e4`](https://github.com/fkchang/rustyruby/commit/4c394e41771595494780b9c068de4ddd96e8a2ce)
taught the compiler to stream the candidate and compare borrowed strings.
It left the matcher Ruby unchanged.

The [paired measurements](../../examples/chat_canvas/scale/matcher/character-paired.json)
record identical matcher source hashes and different compiler hashes.
For 80 candidates of 4,096 characters each, with the first query word
absent, median time fell from **39.05 ms to 4.86 ms (8.0×)**. Median peak
resident memory fell from **3.76 MiB to 1.34 MiB**. Shorter search timings
overlapped. We measured the matcher process, not desktop responsiveness.

The long-field workload appears in both tables in the
[case study](../../examples/chat_canvas/scale/matcher/README.md). The
39.090 ms and 39.05 ms figures come from separate runs. The 20.7× and
8.0× ratios measure different workloads and cannot be multiplied.

## Replay the evidence

From a checkout with Git history, Ruby 3.4+, the rbs 4.x gem, rustc and
rustfmt, run these commands. The reports go to a new temporary directory.

```sh
results=$(mktemp -d)
ruby experiments/ownership/run.rb > "$results/ownership.csv"
ruby experiments/ownership/summary.rb "$results/ownership.csv"
ruby bin/rustyrb explain examples/chat_canvas/hosted/match.rb:10
ruby examples/chat_canvas/scale/matcher/run.rb "$results/matcher.json"
```

The matcher runner checks 509 additional cases against CRuby and compares
the original and current Ruby using the compiler in your checkout. To
isolate a compiler change, follow the [paired run instructions](../../examples/chat_canvas/scale/matcher/README.md#character-iteration-revisit)
with two release binaries built from identical Ruby.

## 6. Index the query without allocating every letter

The [next matcher experiment](../../examples/chat_canvas/scale/matcher/indexed.md)
tackled the other half of `word_cost`. A stable ASCII query can supply its
own index. For Unicode, a single vector of Rust characters gives constant
time access by scalar position. Reads still yield Ruby strings when needed.

With a 128-character word and 2,000 candidates in one process, matching
was 2.65× faster for ASCII and 2.80× faster for Unicode. The standard
short-query cases were inconclusive. The [memory design note](memory-management.md)
uses this example to ask when the compiler needs to allocate, borrow or
share storage in the first place.

## 7. Follow the value into the next method

The [ownership and escape spike](../../experiments/ownership/escape/README.md)
compared three compilers on the same Ruby. For 250 topic requests with 80
distinct terms, stock took 10.86 ms. Local analysis reduced that to 5.57 ms
by borrowing the words and simplifying the tally and tag buffer. Following
the input fields through helper calls brought the median to 5.25 ms, within
the variation of the local build.

A separate 4 KiB helper loop did benefit from looking across calls. Proving
that two successive helpers only read their input took it from 11.26 to
3.37 ms. The practical next step is to test local collection changes in
isolation and look for real applications with repeated cross-method copies.
The cross-method prototype stays under experiments.

## 8. Ship the local analysis

The [production revisit](../../examples/chat_canvas/scale/matcher/local-ownership.md)
held the matcher Ruby fixed and alternated release binaries. Borrowed split
fields, local tally keys and an unaliased tag buffer cut the 250-request
distinct-word batch from 11.26 to 6.10 ms, then 9.54 to 4.62 ms on repeat.
Single requests and ordinary searches were inconclusive. This is the part
of the spike that earned its way into the default compiler.
