# When can a Ruby helper borrow its input?

**Experimental compiler, December 24, 2026.** The shipping compiler and
Red Leader source are unchanged. The strongest Red Leader result was a
**2.07× speedup** on a batch of 250 topic requests with 80 distinct words
each. Local analysis alone achieved 1.95×. For the one-request calls that
Jump actually makes, the timing ranges overlap.

**Follow-up.** [Local analysis now ships](../../../examples/chat_canvas/scale/matcher/local-ownership.md).
The measurements below predate that change. On a new run, stock means the
current CLI. The experimental builds disable the shipping pass so their
own decisions remain observable. For the historical comparison, use
commit `f8833f7`. Cross-method analysis remains experimental.

## One Ruby program, three builds

The [matcher](../../../examples/chat_canvas/hosted/match.rb) turns an input
line into fields, sends those fields to helpers and counts words. A caller
can tell whether two names see the same mutations. It cannot tell whether
reading an unchanged word required allocating another String.

| Build | Decision | Example from the matcher |
| --- | --- | --- |
| Stock | Existing RustyRuby rules | Clone the words vector for `tally`, build an ordered shared hash and copy lookup keys. |
| Local | Follow every use within a method | Borrow split words, count borrowed keys with a local HashMap and keep the unaliased tag buffer in a Vec. |
| Full | Also follow arguments through known Ruby helpers | Borrow the tab-separated fields of the input line through calls to `topics`, `cost` and `word_cost`. |

The difference between **local and full** isolates the additional benefit
of helper summaries. Stock versus local combines several optimizations,
including reducing the number of hash probes. It cannot tell us how much
one allocation or reference count costs.

## Measurements

[Paired samples and compiler decisions](paired.json). Median milliseconds
per fresh process over 12 rotating rounds on an Apple M3 Pro. Brackets
show the middle eight measurements. Timings include launch, input and
output, and exclude compilation. Inputs are synthetic.

| Work | Stock | Local | Full |
| --- | ---: | ---: | ---: |
| One topic request, 80 distinct words | 3.41 [3.09–3.79] | 3.52 [3.17–4.29] | 3.46 [3.03–3.77] |
| 250 requests, 80 distinct words each | 10.86 [10.65–11.03] | 5.57 [5.33–5.69] | 5.25 [4.88–5.90] |
| 250 requests, 80 terms from 10 words | 7.70 [7.25–8.20] | 4.21 [3.98–5.12] | 4.17 [3.92–4.48] |
| 509 mixed parity rows | 8.16 [7.27–8.82] | 5.22 [5.11–5.78] | 5.10 [4.97–5.84] |
| 80 fuzzy candidates | 2.98 [2.81–3.64] | 2.73 [2.51–3.11] | 2.77 [2.69–3.02] |
| 80 long fields, first word misses | 4.79 [4.37–5.12] | 4.67 [4.42–5.08] | 4.84 [4.23–5.22] |
| 2,000 exact candidates, 4,096 characters each | 13.79 [13.20–14.13] | 13.32 [13.11–13.81] | 12.58 [12.32–13.43] |
| Separate 4 KiB helper test | 11.26 [9.75–12.94] | 11.69 [9.95–12.70] | 3.37 [3.17–3.52] |

There was no clear additional win from helper summaries on the normal
80-candidate searches. Even the 2,000-row long-field case has overlapping
local and full ranges. Small differences varied with process launch cost.

Peak resident memory for the distinct-word batch was 1.75, 1.31 and
1.41 MiB respectively, measured separately with six launches per build
using macOS `/usr/bin/time -l`. The ranges overlap. No allocation counter
or desktop memory measurement was used.

## Why the helper benchmark differs

The [helper fixture](helper.rb) repeatedly assigns a 4 KiB input to a local
and passes it through two Ruby methods to `start_with?`. A method-local
analysis stops at the first unknown call. Following both helpers proves
that the local can borrow the input.

```rust
// Stock and local
let mut v_snapshot = (v_payload).to_string();
// Full
let v_snapshot: &str = v_payload;
```

Stock and local produced identical Rust for this fixture. The full build
was **3.34× faster than stock** over 100,000 iterations. The repeated
prefix check is deliberately simple. Rust may also hoist or eliminate
work once the copy disappears. This measures the effect of the generated
program, not a cost per allocation. Peak RSS stayed near 1.2 MiB because
the copies are short lived.

## How the spike works

[Analysis](analysis.rb) indexes Prism definitions, reads and parent nodes
per top-level method. It checks both sides of branches and follows required
positional arguments into known helpers. It caches a read-only answer per
parameter. Recursion, shadowing, reassignment, unknown calls and unrecognized
captures can stop a proof. A read-only summary concerns the input itself.
A derived result can still own a copy.

[Compiler](compiler.rb) is a separate subclass loaded by the experiment.
It can borrow String aliases, move a final owned String, borrow split
fields, keep a private append buffer local and replace a fetch-only tally
with a local map. It keeps checked counts and bounds. A field stored in
the output tag array becomes owned. The analysis never holds a hash borrow
or I/O lock across a helper.

The supported shapes are narrow. Split handles whitespace or a nonempty
literal delimiter with limit −1, from a stable local or its chomped value.
The analysis recognizes selected method names and synchronous loops.
This is not a whole-program proof for dynamic dispatch, arbitrary
callbacks, classes, native plugins or general object graphs. The prototype
does not ship in the gem. Before promotion, use typed call resolution,
check lifetimes across control-flow joins and test more apps. The
[checks](check.rb) include a retained return on one branch, field storage,
a callback capture, alias mutation, source rebinding and ordered keys.

## Reproduce or revisit

From the checkout root with Ruby 3.4+, Rust, Git history including
`b1a64e8` and a fresh output directory name, run

```sh
ruby experiments/ownership/escape/check.rb
ruby experiments/ownership/escape/run.rb /tmp/ownership-revisit
```

[The runner](run.rb) uses the [existing Red Leader protocol](../../../examples/chat_canvas/scale/matcher/README.md)
and calls the compiler's release build path for the prototype. It refuses
an existing destination. The [revisit](revisit.json) checks both the frozen
and current Ruby against the original CRuby oracle and baseline fingerprints.
The paired study uses the current matcher for all three builds and checks
each timed output against CRuby. The three larger searches repeat the
80-row inputs 25 times in one process. On other operating systems the RSS
field is null.

Use the paired comparisons to attribute gains. Comparing the revisit to
Red Leader's first baseline also includes the earlier character optimizations.
The reports record the base compiler and separate experiment hashes. Read
the [memory management design note](../../../docs/engineering/memory-management.md)
for the tradeoffs behind the experiment.
