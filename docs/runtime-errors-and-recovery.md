# Runtime errors and recovery

## Implemented: readable REPL failures

The REPL distinguishes frontend rejection from failure during native execution.
A type/syntax/unsupported-feature rejection preserves the current session. A
native panic still resets it, because some statements and mutations may already
have run. Neither path replays earlier submissions.

Ordinary runtime failures no longer dump a Rust backtrace:

```text
session:1 (submission 1): Runtime error: integer division by zero
  1 | 2 / 0
Session reset; prior effects are not undone or replayed.
Use --rust-backtrace when starting the REPL for native details.
```

Add `--rust-backtrace` to the usual launch command to show the original Rust
panic details as well as the short Ruby-facing message. This is a startup option,
not a Ruby method or a rescue mechanism. Native compiler diagnostics, transport
errors, timeouts, and output-limit failures remain separate backend errors.

### Location coverage

The compiler attaches source offsets to checked integer arithmetic (including
separate division-by-zero and division-overflow messages), hash `fetch`, hash
integer updates, and checked array `fetch`. The REPL maps those offsets back to
original submissions. A failure in an earlier helper points to its definition
and identifies the submission that called it.

Untagged native panics get a concise message without an invented Ruby location.
For example, the shared hash runtime's new-key-during-iteration guard currently
has no per-call source tag. This is bounded location coverage, not general Rust
stack-to-Ruby mapping. Floating-point division retains its current floating-point
semantics; it is not reclassified as integer division by zero.

### Transport and state

A panic hook is installed once per native session. It emits a nonce-prefixed,
hex-encoded panic message on a separate protocol line. The existing completion
guard still determines whether execution finished; the presence of a panic
message alone is not treated as proof that the cell failed. In backtrace mode,
the hook also invokes the original Rust hook. Protocol lines are removed before
output is shown.

Normal-mode output emitted before a failure is preserved, including user text
that happens to resemble a backtrace. Verbose mode groups captured backend output
with native details; this prototype still combines native stdout/stderr rather
than providing independently ordered channels. This remains a controlled local
protocol with the existing timeout/output bounds, not an interface for untrusted
native code. Reset installs a fresh hook and clears variables, `_`, definitions,
and completion metadata. External effects are not undone.

Standalone executables still use normal Rust panic behavior. The source tags are
REPL-only; readable REPL reporting does not add a runtime exception system to
compiled applications.

## Current exception support

The application compiler has a narrow lowering for a method containing one hash
`fetch` and one `rescue KeyError` fallback expression of the same value type.
That lowers the lookup to a conditional fallback. It does not catch arbitrary
panics or implement general Ruby exceptions. The REPL currently rejects rescue
syntax. General `raise`, `ensure`, `retry`, custom exception classes, and
`rescue ZeroDivisionError` are not implemented.

## Result first, rescue later

[First-class Result and explicit propagation](result-model.md) is now implemented
as a bounded core feature. Use `File.read_result`, `returns Result.of(T, E)`, explicit
`.value!`, and exhaustive Ok/Err matching. Native IO errors retain their Rust type;
Err values do not panic or reset the REPL. Owned Result moves and `_` are tracked.

General rescue remains deferred. Ordinary division and existing File.read behavior
have not been silently converted into Result producers. Top-level propagation is
rejected; a caller handles the returned Result or delegates propagation to a declared
helper. Failed `.expect` and unexpected panics retain reset behavior. Future support
for errors escaping a top-level submission would still require its own partial-state
contract. See the Result guide for the exact supported types and ownership limits.

## References

- [REPL backend and panic transport](../lib/rustyruby/evcxr_process.rb)
- [Tagged runtime checks](../lib/rustyruby/app_runtime_diagnostics.rb)
- [Live runtime-error checks](../spec/verify_repl_runtime_errors.rb)
- [Current KeyError fallback lowering](../lib/rustyruby/app_hashes.rb)
- [Differences from Ruby](differences-from-ruby.md)
