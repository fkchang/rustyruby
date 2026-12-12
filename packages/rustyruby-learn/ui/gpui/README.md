# Native learning browser

The Ruby declaration in `app.rb` selects the learning browser through a
dedicated build-time GPUI binding. Its native executable starts the shared
learning core for catalog, selection, source, Run, and Check. The core owns
the examples and judges Check results. Output appears when the action
completes. Closing the window or choosing Quit while an example is running
shows “Finishing current example...” until the core exits and both pipes
are drained.

## Build

From the repository root, select Ruby 3.4 or newer and have Rust 1.100.1
available through rustup. Run the build and targeted tests with that Ruby.

```sh
ruby spec/verify_learn_gpui.rb
ruby packages/rustyruby-learn/ui/gpui/build.rb
```

The macOS bundle is written under `target/learn-gpui-verification`. Set
`LEARN_GPUI_TARGET_DIR` to reuse Cargo build artifacts. For a standalone
executable, `rustyrb build --plugin` can load
`packages/rustyruby-learn/rustyruby/bindings/learn_gpui.rb` for the same app
declaration.

## Run with the shared core

Start from the configured Ruby environment that can already run your
`rustyrb` launcher. For RVM, select the intended Ruby and gemset first so
`GEM_HOME` and `GEM_PATH` are inherited alongside `PATH`. The native
executable forwards the inherited environment to the shared core. No
environment variables or credentials are stored in the app bundle. Invoke
the bundle executable directly to use the shell's configured environment.

```sh
APP="$PWD/target/learn-gpui-verification/RustyRuby Examples.app"
ROOT="$PWD/packages/rustyruby-learn"
CORE=/absolute/path/to/shared/learn-core
RUSTYRB=/absolute/path/to/configured/rustyrb

RUBY="$(command -v ruby)"
export PATH="$(dirname "$RUBY"):$PATH"

"$APP/Contents/MacOS/LearnBrowser" \
  --core "$CORE" --root "$ROOT" --rustyrb "$RUSTYRB"
```

Use the exact same `CORE` executable for the terminal adapter. To exercise a
supplied shared core from the GPUI adapter's headless verifier, export
`LEARN_CORE="$CORE"`, `LEARN_ROOT="$ROOT"`, and
`LEARN_RUSTYRB="$RUSTYRB"` before running the test command.

Select an example to view its read-only source. Tab reaches the controls and
the text panes. Standard Select All and Copy work in those panes. Use the
buttons or the Example menu for Run and Check. The shortcuts are Command-R
and Command-Shift-R on macOS, and use Control elsewhere. During a job,
selection and both action controls are disabled. Command-Q, Control-Q on
other platforms, or the normal window close control requests a graceful
exit. The browser has no Stop button.
