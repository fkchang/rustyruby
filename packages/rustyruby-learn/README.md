# RustyRuby examples core

This first increment provides three fixed examples and one compiled Ruby
controller executable for terminal and desktop adapters. The controller's
protocol and adapter responsibilities are in [CONTRACT.md](CONTRACT.md).

## Build and inspect

From the repository root, with a Rust toolchain and Ruby 3.4 or newer selected
on `PATH`:

```sh
RUBY="$(command -v ruby)"
export PATH="$(dirname "$RUBY"):$PATH"
RUSTYRB="$PWD/bin/rustyrb"
PACKAGE="$PWD/packages/rustyruby-learn"
CORE="$PWD/target/learning-app/learn-core"
mkdir -p "$PWD/target/learning-app"
"$RUBY" "$RUSTYRB" build --force --plugin \
  "$PWD/packages/rustyruby-process-stream/rustyruby/bindings/process_stream.rb" \
  "$PACKAGE/core.rb" --out "$CORE"
"$CORE" catalog "$PACKAGE" '' "$RUSTYRB"
"$CORE" select "$PACKAGE" transform "$RUSTYRB"
"$CORE" source "$PACKAGE" transform "$RUSTYRB"
"$CORE" run "$PACKAGE" hello "$RUSTYRB"
"$CORE" check "$PACKAGE" native-spec "$RUSTYRB"
```

`rustyrb build` and later `rustyrb run`/`test` are compiler tooling. They
may run under CRuby. `learn-core` and the examples run as native Rust
executables. If the compiler launcher is missing, Run/Check reports
`spawn_error`; the controller never interprets the fixture with CRuby. The
desktop launcher must provide the same configured compiler/Ruby environment
that the terminal build used, or an explicit installed compiler executable.
In particular, preserve the selected Ruby executable's directory on `PATH`
because the compiler launcher's shebang resolves `ruby` there.

The core calls `stream.wait` before draining child events. It reports
`started` when the action begins, but example output records arrive after the
compiler child completes, not incrementally while it runs.

The adapters must both use the exact `CORE` artifact. They defer normal
close/quit while a job runs, show a finishing message, drain its terminal
result, wait for process exit and full stream drain, then close the stream
handle before exiting. There is no Stop action or interactive child input in
this increment.

## Targeted verification

Run `"$RUBY" spec/verify_learn_core.rb` with the same selected Ruby 3.4 or
newer and `PATH` setup shown above.

The verifier builds and invokes the native core, runs the shipped compiled
fixtures, checks output/error protocol edges, and rebuilds a changed copy of
the Ruby core to confirm its native output changes.
