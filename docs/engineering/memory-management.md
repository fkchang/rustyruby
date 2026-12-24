# How much memory management can the compiler remove?

The compiler now ships the character index and a conservative
[local ownership pass](../../examples/chat_canvas/scale/matcher/local-ownership.md).
The [spike](../../experiments/ownership/escape/README.md) also follows calls
between methods. That remains experimental. Arenas and tracing collection
remain proposals.

RustyRuby already generates ordinary Rust values with deterministic
destruction. It uses reference-counted handles where Ruby code needs to
observe the same object through several names. For instance, the
[ordered hash runtime](../../lib/rustyruby/app_hash_runtime.rb) uses
`Rc<RefCell<...>>`. Cloning the handle preserves identity. Cloning a
String copies its contents. A tracing collector would not, by itself,
remove either of those costs.

## Start with what the caller can observe

Consider three uses of the same Ruby expression.

| Use | What must survive? | Current choice when eligible |
| --- | --- | --- |
| `word.chars.each { ... }` | The current character until its last use | A slice of the original UTF-8 text |
| `letters = word.chars` followed by indexed reads | Random access by Unicode scalar position | Borrowed ASCII bytes or one packed vector of Rust characters |
| `other = letters`, then `other << "!"` | One mutable array seen through both names | Materialized strings and shared array storage |

The [Red Leader study](../../examples/chat_canvas/scale/matcher/indexed.md)
shows why this matters. The index eliminated per-letter String allocations
even though the Ruby code still reads like it has an Array. The matcher
keeps results only for one query. A desktop editor can keep state for days.
They need different lifetime decisions.

## How far to take the analysis

Track how each allocation is used across assignments, branches, returns,
field stores and callbacks. Summarize whether a helper only reads an input,
mutates it, retains it or returns an alias. Treat unknown calls conservatively.

1. **Borrow** while the owner remains valid. Copy a small result if borrowing
   it would keep a large input alive. Never hold a mutable borrow or stream
   lock across arbitrary callbacks.
2. **Move** a uniquely owned value at its last use. Use a plain mutable
   collection when no other name can observe it. Preserve iteration order,
   defaults and checked arithmetic independently of ownership.
3. **Share** when identity is observable. A naive copy-on-write array would
   break the example above because pushing through one name must update
   both. Shared ownership across threads also needs thread-safe contents.
4. **Keep the existing fallback** whenever the analysis cannot prove the
   cheaper representation safe. Inline RBS describes types. A read-only
   parameter alone cannot establish that no other alias mutates its source.

## What about arenas or a collector?

An arena is worth testing for temporary query data that all expires together.
Reset it after the last worker and callback finishes. Move results that
escape into owned storage first. A long-lived arena can pin the largest
request's allocation, so measure retained capacity after a large request
followed by many small ones. Keep resource cleanup explicit for files,
child processes and database transactions.

Reference counting alone cannot reclaim strong cycles. Use weak back-links
only where the relationship really is non-owning. If future Ruby support
requires arbitrary cyclic graphs, benchmark a collector limited to those
graphs against explicit ownership. Introducing a tracing heap throughout
the current typed subset would add complexity without evidence that it
improves this workload.

## What would justify the next change?

First measure a repeated read-only helper that currently clones Strings
or hash values. Compare the existing output with a borrowed version on
identical inputs. Include a returned slice of a large source, mutation
through an alias and a callback that retains a value. Check CRuby behavior
first. Then measure allocations, bytes copied, peak and retained memory,
and latency over many requests. Keep the simpler representation when
the difference falls within run-to-run variation.

[Investigation and commit history](ruby-to-rust-performance.md)
