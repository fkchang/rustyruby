# Rusby: method-level native compilation

Inspected December 8, 2026: [rambler-digital-solutions/rusby](https://github.com/rambler-digital-solutions/rusby),
commit `646c913d6bc7cb6d994c01f9acb0405fab819bf0`, dated October 5, 2016.
This is a source study plus two narrow checks, not a successful execution of its
historical dependency stack or a performance comparison.

## What is valuable

Rusby's useful product idea is **opt in one method, preserve its callers**. Its
README describes a `rusby!` marker before an ordinary Ruby method. A class extends
`Rusby::Core`; the method body and normal invocation remain Ruby-shaped.

That fits a separate ruby2rust use case: a Rails application retains its routing,
models, and runtime while selected CPU-heavy methods execute natively. Our current
standalone executables and Rust-library tests do not yet implement that CRuby
extension path. It needs an additional native-library target and Ruby-call bridge.

Rusby also supplies a compact source of realistic subset candidates: its examples
include Levenshtein distance, quicksort, weighted selection, numeric addition, and
string interpolation. The Levenshtein example is especially relevant to our
[existing experiment](../experiments/strsim_spec/STUDY.md).

## Actual execution path

The inspected [Core](../reference/rusby/lib/rusby/core.rb) hooks `method_added` and
wraps methods. On a first invocation it:

1. Executes the Ruby method and records argument/result classes.
2. For arrays, records only the first element's class.
3. For a marked method, extracts source, generates Rust, and expands some helper
   calls through source scanning.
4. Builds a shared library and attaches an FFI wrapper.
5. Repeatedly executes the original and native implementations with the supplied
   arguments for timing, then replaces the method.

The [builder](../reference/rusby/lib/rusby/builder.rb) invokes rustc directly and
the [profiler](../reference/rusby/lib/rusby/profiler.rb) includes the Ruby-facing
FFI wrapper in the native timing path. Including conversion overhead is a good
idea for measuring end-to-end benefit. Its configured `BOOST_THRESHOLD = -1e6`
does not enforce a meaningful requirement that native execution be faster.

## What we should change in a modern implementation

| Rusby mechanism | Proposed ruby2rust approach |
| --- | --- |
| Marker on a method | Keep opt-in selection and unchanged call sites. |
| First-call sample determines types | Use static inference plus explicit boundary signatures where needed; observed test inputs may inform a proposed signature, not establish a universal contract. |
| First request compiles and benchmarks | Build in development/CI or an explicit command, not by replaying production calls. |
| Benchmark chooses implementation | First establish correctness; benchmark representative input sizes with conversion costs included. Make backend choice visible. |
| Shared library via FFI | Use a deliberate Ruby-extension or C-ABI bridge with owned-result and error contracts. |
| Ruby method retained | Keep explicit Ruby/native modes so the same specs can validate both. |
| Source regexes find helpers | Use Prism symbols and a supported call graph; selected methods may require compiling reachable helpers. |

Do not automatically run a Rails method repeatedly with real request arguments.
It might write rows, send messages, mutate inputs, read changing state, or perform
other effects. Even a pure method can have very different type shapes and costs
on later inputs. An empty array cannot supply an element type from its first
element. The profiler does not compare results as a correctness gate.

Avoid a fallback policy that catches every native failure and silently reruns
Ruby: a partially executed operation might already have effects. Select a backend
before execution or restrict fallback to clearly defined pre-execution failures.

## Concrete FFI lifetime defect

The [type templates](../reference/rusby/rust.yaml) return strings using:

```rust
CString::new(result).unwrap().as_ptr()
```

The temporary CString is dropped, leaving the returned raw pointer invalid.
Unlike the earlier ruby2rust array-return compiler error, raw pointers do not
carry the borrow lifetime required to reject this return as a type error.

A compile-only reproduction on the available modern rustc exited successfully
but emitted the diagnostic: "a dangling pointer will be produced because the
temporary `CString` will be dropped." No pointer was dereferenced in this study.
Binding the CString to a local inside that returning function would not repair
the ownership transfer: the caller needs a valid lifetime and a defined cleanup
mechanism, or a copied Ruby-owned string through a proper extension bridge.

Other boundary limitations include `Fixnum` mapped to `i32`, mutable array
arguments copied into FFI buffers, and limited returned-array conversion. This
is not a general preservation of Ruby integer, object-identity, mutation, or
encoding semantics. Those contracts need explicit tests before borrowing any
implementation technique. The historical native bridge should not be copied as-is.

## Syntax candidates suggested by the examples

These are candidates for future supported-subset work, not new support claims.

| Construct | Why useful | Contract to preserve |
| --- | --- | --- |
| Numeric `-=` alongside our new `+=` | Loop counters and numerical algorithms | Existing overflow and local-type rules. |
| `(start..finish).each` / exclusive ranges | Concise bounded loops | Inclusive versus exclusive endpoints, descending/empty ranges, and overflow. |
| `Array.new(size, initial)` and block initialization | Working buffers and matrices | Ruby's shared fill-object semantics versus separately evaluated block results. |
| Indexed array assignment | Dynamic-programming rows and in-place algorithms | Bounds, extension/nil filling, aliasing, and mutation visibility. |
| Parallel assignment / swaps | Quicksort and state updates | Evaluate RHS values before writing any LHS target. |
| `loop` and post-test loops | Search/partition algorithms | Run the body at least once where Ruby requires it. |
| Recursion and private helpers | Compile a selected algorithm's call graph | Type signatures, reachability, and appropriate ownership of arguments. |
| Convenient string indexing | Familiar string algorithms | Character versus byte semantics, negative indexes, and missing values. |

Rusby's matrix [preprocessor](../reference/rusby/lib/rusby/preprocessor.rb)
rewrites nested `Array.new` to a zero-filled Rust matrix. Ordinary `Array.new(n)`
contains nil, so this is not a generally valid translation merely because it
works for an algorithm that overwrites every read cell. Our lowering should
model the source semantics or accept explicit initialization, not adopt that
rewrite globally.

Its string [postprocessor](../reference/rusby/lib/rusby/postprocessor.rb) rewrites
index access to `.chars().nth(index)`. That requires semantic care and can make
repeated indexing expensive. Our explicit character-array port is another point
in the design space, not an automatic performance winner.

The included generator specs mainly compare emitted strings. Useful syntax
regressions should additionally compile and execute, compare Ruby/native behavior,
and include empty inputs, Unicode, integer limits, and mutation effects.

## Possible method-level UX

Illustrative only:

```ruby
class Similarity
  extend Ruby2Rust::Native

  native def distance(left, right)
    # Ordinary supported Ruby implementation.
  end
end
```

Prism accepted a `native def ... end` declaration in a parse-only check. That
spelling does not require new Ruby grammar, but the `Ruby2Rust::Native` module
and its semantics do not exist. `native :distance` after a definition is another
possible surface; no syntax choice has been finalized.

For a first extension proof, use a stateless method over supported primitive
values, with a shared Minitest::Spec contract and explicit Ruby/native execution
modes. Our Levenshtein function is a concrete candidate. Measure boundary costs
at several input sizes rather than assuming the compiled body dominates.

The extension target must settle signatures and mismatch errors, data conversion
and ownership, panic/error translation, whether the GVL may be released, and
build-artifact compatibility with Ruby/platform versions. Rails integration must
also account for reloading and stable method registration. Do not imply that
arbitrary ActiveRecord instances, callbacks, or database I/O become native merely
because the entry method is marked.

No extension implementation or old Rusby dependency installation was attempted.
The independent SeaORM work is unaffected. The source is MIT-licensed; retain its
license notice if actual source is reused. This study adopts design lessons,
not upstream implementation code.
