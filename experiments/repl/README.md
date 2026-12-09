# Persistent scalar Ruby prompt over Evcxr

**Question:** Can Evcxr retain native scalar values across Ruby submissions?
**Status:** Optional-backend prototype. **Reproduce:** Install the specified
Evcxr and Rust components, then run the command below. **Limits:** This prompt
supports a bounded scalar subset and resets state after native failure.

This is the small feasibility prototype: ruby2rust compiles Ruby submissions,
while an Evcxr process retains the resulting native values. Earlier statements
are re-analyzed as compiler input, but are not executed again.

It is verified with Evcxr **0.23.0**, Rust **1.98.1**, and Ruby **3.4.10** on
macOS arm64. This process wrapper requires a POSIX environment. It is not an
IRB replacement or a complete interactive implementation of ruby2rust.

## Start it

The REPL backend is optional and is not installed by ordinary `ruby2rust setup`.
Use a supported Evcxr 0.23.x binary and install `rust-src` for the selected Rust
toolchain. One installation route is:

```sh
rustup toolchain install 1.98.1 --profile minimal
rustup component add rust-src --toolchain 1.98.1
cargo +1.98.1 install --locked evcxr_repl --version 0.23.0
RUSTUP_TOOLCHAIN=1.98.1 ruby2rust repl
```

Alternatively, use a [prebuilt Evcxr release](https://github.com/evcxr/evcxr/releases/tag/v0.23.0)
and pass its executable path with `--evcxr`. In the development checkout used for
the proof, with Ruby 3.4+ active:

```sh
RUSTUP_TOOLCHAIN=1.98.1 ruby bin/ruby2rust repl \
  --evcxr reference/evcxr-tools/evcxr-v0.23.0-aarch64-apple-darwin/evcxr
```

The executable in `reference/` is ignored research tooling, not part of the gem.
The selected toolchain is applied to the subprocess, not made the global default.
Rust source components were added only to the selected 1.98.1 toolchain for this
experiment. No Evcxr binary was installed onto the user's global PATH.

## A session

```text
r2r> score = 12
r2r> puts "this happens once"
this happens once
r2r> score += 3
r2r> puts score
15
r2r> def double(value)
 ...   value * 2
 ... end
r2r> puts double(score)
30
```

Use `puts` to display results. This version does not automatically inspect every
expression or assignment result. A helper definition is retained as source and
compiled when a call supplies the types needed by the existing compiler.

- `:rust` shows the generated Rust for the last accepted submission. An unused
  definition can produce no Rust yet.
- `:reset` starts a new native session and clears compiler history. Prior effects
  are not undone or replayed.
- `:quit` / `:exit`, or EOF, closes the session.
- Multiline definitions continue until the parser sees complete input. Incomplete
  input at EOF is discarded rather than executed.

## State and failure contract

Assignments, arithmetic, strings, booleans, helpers, and `puts` use the existing
scalar compiler path. Local types must remain consistent. Arrays, records,
classes, imports, native bindings, async, method redefinition, completion, and
editable history are outside this initial surface. Unsupported input is rejected;
it does not silently fall back to Ruby execution.

A frontend syntax/type rejection preserves the existing session. Native execution
errors, including a panic, cause a full reset because some effects or mutations
may already have happened. There is no rollback and no automatic replay. The
frontend commits its source history only after a completed native evaluation.

The compiler re-analyzes accumulated Ruby and checks that previously emitted
executable statements remain an identical prefix. It then submits only the new
statements and required helper definitions. If earlier generated work changes,
the submission is refused. A future full REPL needs a richer incremental compiler
interface; this proof deliberately avoids rewriting the main compiler architecture.

## Transport limitations

The wrapper launches `evcxr --disable-readline --ide-mode`, using its success/failure
markers plus a unique per-cell completion guard. The guard distinguishes a fully
completed cell from a caught panic; Evcxr's success marker alone does not prove
that execution reached the end of the cell.

It uses a private temporary Evcxr configuration/history directory, so a user's
Evcxr prelude is not executed unexpectedly. stdout/stderr are combined for this
prototype and terminal color escapes are stripped. On native failure captured
output is included in the diagnostic. Protocol control characters U+0091/U+0092
are rejected in source string literals. This is a controlled prototype interface,
not a general-purpose secure protocol for arbitrary Rust or untrusted code.

Each evaluation has a 120-second timeout and a 1 MiB buffered-output limit. A
timeout/output-limit failure resets the session; it cannot undo side effects.
Ctrl-C ends the session and discards native state. The first evaluation can take
longer while Evcxr initializes its compilation environment. No latency guarantee
or production packaging claim is made.

Frontend errors name a `session` source line. Backend errors still describe
generated Rust; richer source mapping is deferred. Replacing terminal transport
with an Evcxr library helper remains an option if this prototype proves valuable.

## Verification

```sh
RUSTUP_TOOLCHAIN=1.98.1 RUBY2RUST_EVCXR=/absolute/path/to/evcxr \
  ruby spec/verify_repl.rb
```

The checks exercise compiler deltas, persistent locals and helper definitions,
exactly-once output, type/unsupported-input recovery, Unicode, prompt-like user
output, panic reset, explicit reset, incomplete EOF, and an actual PTY session
with multiline input. `verify_repl.rb` requires a real Evcxr executable; it does
not claim an engine test passed when that optional dependency is missing.
