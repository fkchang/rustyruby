# Result model proof

**Question:** Can Ruby-like syntax preserve Rust Result values, concrete error types,
explicit propagation, and ownership without constructing a general exception system?

**Status:** Verified handwritten Rust semantics and compile-fail checks. Core Result
is now implemented separately; see the [current guide](../../docs/result-model.md).
The syntax fixture here preserves the original proposal, including illustrative
native binding names that are not current APIs.

```sh
ruby experiments/result_model/verify.rb
```

Requires Ruby 3.4+ with Prism and rustc on PATH. Uses only Rust's standard library;
no crates or network access are needed. Build artifacts live in a temporary directory.

- `semantics.rs`: six tests for Result/Option behavior, matching, propagation,
  native error preservation, and explicit concrete-enum conversion.
- `verify.rb`: runs those tests, checks four expected Rust compilation failures,
  and parses the proposed Ruby spelling.
- `proposed_syntax.rb.txt`: illustrative syntax only; **do not run as rustyruby code**.

The [design](../../docs/result-model.md) describes the source contract and the
required compiler/REPL ownership work. `.value!` already exists for bounded SeaORM
outcomes; that precedent must not be confused with a general core Result feature.
