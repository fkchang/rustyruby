# Result values and explicit propagation

**Status: implemented bounded core feature**, verified in standalone programs and
the Evcxr REPL. General `rescue` remains deferred. This guide replaces the earlier
Result design sketch; APIs not listed here must not be assumed available.

## A working example

```ruby
def welcome_message(path)
  returns Result.of(String, IOError)
  text = File.read_result(path).value!
  Ok("Welcome: #{text.chomp}")
end

outcome = welcome_message("greeting.txt")
message = case outcome
in Ok(text)
  text
in Err(error)
  warn error.message
  "Welcome!"
end
puts message
```

The [runnable example](../examples/results/README.md) includes an input file and
commands for both success and failure. These are rustyruby features, not ordinary
CRuby APIs: CRuby has no built-in `returns Result.of` declaration or `File.read_result`.

`File.read_result(path)` calls Rust `std::fs::read_to_string` and returns
`Result<String, std::io::Error>`. `IOError` is the rustyruby type name for that native
payload here, not a thrown Ruby exception. `error.message` borrows the native error
and formats its message. It does not erase or clone the error object.

The normal call produces a Result value. `.value!` explicitly propagates Err from
the declared helper, skipping its remaining work. `Ok(...)` marks success. The
caller chooses how to handle the two variants. Ordinary `/`, `File.read`, and
other existing operations retain their previous behavior; they have not all been
silently converted into Result producers.

## The departure from Ruby

Ruby typically interrupts `File.read` by raising an exception; a surrounding
`rescue` handles it. Here, a failed read returns an ordinary `Err` value. Code after
the call keeps running unless it explicitly propagates with `.value!`, matches the
result, or deliberately panics with `.expect`.

```ruby
outcome = File.read_result("missing.txt")
puts "The attempt finished"  # runs even when outcome contains Err
puts outcome.err?           # true for a failed read
```

A Result cannot be used as its successful value or as a truthy condition. `.ok?`
and `.err?` are Boolean predicates. They borrow the Result and leave it usable.
They do not by themselves expose a payload: use an exhaustive match, `.value!` in
a Result-returning helper, or explicit `.expect`.

## Constructing and declaring Results

```ruby
success = Result.of(Integer, String).ok(42)
failure = Result.of(Integer, String).err("invalid input")
```

Use these typed constructors at the prompt or anywhere there is no return-type
context. Inside a helper whose first statement is `returns Result.of(T, E)`, use
`Ok(value)` and `Err(error)`:

```ruby
def twice(value)
  returns Result.of(Integer, String)
  if value < 0
    Err("negative input")
  else
    Ok(value * 2)
  end
end

def incremented(value)
  returns Result.of(Integer, String)
  number = twice(value).value!
  Ok(number + 1)
end
```

The declaration is compile-time metadata. Every explicit return and the final
expression must produce the declared Result type; an ordinary scalar tail is not
automatically wrapped in Ok. The same declaration works in ordinary instance
methods. Required positional arguments and the existing one-signature-per-method
restriction still apply.

Supported T/E descriptors: `String`, `Symbol`, `Integer`, `Float`, `Boolean`,
`NilClass` (Rust unit), `IOError`, and supported `Hash.of(...)` types. `Boolean` is
a type marker; `Ok(nil)` can construct a `Result.of(NilClass, E)`. Error payloads
need not inherit from a universal error class—String is a valid E.

Nested Result descriptors, arrays/class instances as payload descriptors, arbitrary
native-error registrations, generic type variables, and implicit error conversions
are outside this first increment. `.value!` requires the same E as its enclosing
declaration. Unknown conversions are rejected rather than boxed or converted to text.

## What the operations do

| Operation | Behavior | Ownership |
| --- | --- | --- |
| `result.ok?`, `result.err?` | Boolean test | Borrows. |
| `puts result`, interpolation, REPL display | Format Ok/Err without throwing | Borrows while formatting. |
| `copy = result` | Transfer the Result to another local | Moves; the old name is no longer usable. |
| `case result; in Ok(value); in Err(error)` | Handle either variant | Consumes the Result. |
| `result.value!` | Extract Ok or return Err from the helper | Consumes; requires a Result return declaration. |
| `result.expect("reason")` | Assert success; Err panics | Consumes; a REPL panic resets the session. |

Core Results and native IO errors are treated as owned values even when a particular
payload type is copyable. Their moves do not require `Clone`. Other Ruby-like
values retain the compiler's existing copy/shared-storage conventions; this is not
a new universal move model for Strings, arrays, or hashes.

The match must contain exactly one `Ok(name)` and one `Err(name)` arm, with one
named payload each. Guards, wildcard arms, nested patterns, and `else` are not yet
supported. Payload bindings are local to their arm, following the generated Rust
scope; do not expect Ruby's pattern-bound locals to be available after the match.
Value-producing arms must return consistent types. Explicit `return Ok(...)` or
`return Err(...)` inside helper arms is supported.

A native IO error extracted by a match is itself owned. Its `.message` operation
borrows; passing it onward or putting it in Err moves it. Use after move is a
frontend ownership error rather than an intentional native failure.

## REPL behavior

```text
rustyrb> result = Result.of(Integer, String).err("not ready")
=> Err("not ready")
rustyrb> result.err?
=> true
rustyrb> result
=> Err("not ready")
```

Err-as-data reaches normal completion, commits the submission, and does not reset
the session. `_` can retain a Result without cloning it. For owned values it names
the same stored binding; consuming either name invalidates the other name for that
old binding. Predicates, display, comments, and a rejected submission do not move it.

Rebinding a named Result creates a new storage version. `_` does not silently
redirect to that new version while the current submission is executing:

```ruby
saved = Result.of(Integer, String).ok(1)
saved = Result.of(Integer, String).ok(2); _.expect("old")  # => 1
saved.expect("new")                                     # => 2
```

After a successful expression, `_` names that expression's result. Storage no
longer reachable through a live name or the current `_` is released. Receiver
completion understands Result methods and omits consumed named receivers.

Top-level `.value!` is rejected: there is no implicit Result boundary at the prompt.
Match the Result or call a helper declared to return Result. Panics, including a
failed `.expect`, retain the existing reset policy. Neither matching nor propagation
rolls back mutations or external effects that already happened.

## Initial ownership and callback limits

- Results/native IO errors cannot yet be stored in arrays, hash entries, ordinary
  class fields, or records. Keep them in owned locals and helper arguments/results.
- Moves across conditional branches are checked conservatively. A possible move
  makes the old binding unavailable afterward. Some programs Rust could accept
  after more detailed control-flow analysis may be rejected by this first pass.
- Reassigning an existing owned Result inside a branch or loop is not supported.
  Return a new Result instead. Straight-line rebinding is supported.
- A repeated block/loop cannot consume a Result created outside it, including in
  its condition. Create a fresh Result inside the iteration or consume it outside.
- `each`/`while` lowered as loops can propagate from fresh per-iteration Results
  inside a declared Result helper. Collection callbacks such as `map` do not inherit
  that propagation boundary. Result-valued collections are not implemented.
- Native callbacks cannot capture outer owned Results yet. Existing binding-specific
  Result scopes and outcomes remain separate from the core Result type.

These are compiler limits, not claims that Rust cannot express those patterns.
Use explicit boundaries and read ownership diagnostics before attempting workarounds.

A discarded Result expression currently relies on Rust's `unused_must_use`
warning; it is not silently converted into a panic. Assignment and intentional
REPL display count as using the value. There is not yet a separate frontend
unused-Result warning.

## Native integration and generated code

The first native producer is `File.read_result`; the compiler retains its concrete
`std::io::Error`. There is no `Box<dyn Error>` default, universal Ruby exception
hierarchy, panic-to-Result conversion, or string-based error classification.

A helper with `.value!` emits a normal Rust `Result<T, E>` return signature and `?`.
Matching emits a Rust `match`. Formatting borrows Results; error payloads need not
be cloned to retain them at the prompt. Moving a Result into a helper passes it by
value. Infallible helpers remain infallible unless explicitly declared otherwise.

The SeaORM adapter's existing `.value!` lowers its bounded outcome through
`.checked()?` under that adapter's capability rules. It is not automatically
interchangeable with core Result, and this increment does not change its lifecycle
or implicit model-operation policy. Future native binding metadata should expose
additional concrete Result/error types deliberately.

## Verification and further work

```sh
ruby spec/verify_results.rb
RUSTUP_TOOLCHAIN=1.98.1 RUSTYRUBY_EVCXR=/absolute/path/to/evcxr \
  ruby spec/verify_results.rb
```

Checks cover standalone and REPL execution, native non-Clone errors, exact
propagation, matching, borrowed display, move diagnostics, rebinding, `_`, helper
and class-method returns, loop boundaries, cross-file storage, and explicit panic.
The [original Rust proof](../experiments/result_model/README.md) remains useful
research evidence but is no longer the only validation.

General rescue stays deferred. So do wider native adapters, borrowed match syntax,
error-conversion APIs, and Result-valued collections. A Ruby-developer tutorial/blog
series is [registered for later](tutorials/ruby-developer-series.md), with executable
examples and explicit Ruby-versus-rustyruby comparisons as its acceptance criteria.
