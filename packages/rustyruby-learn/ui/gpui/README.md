# Native learning editor

The Ruby declaration in `app.rb` builds a native GPUI editor. Use the shared
**v2** native learning core described in the package's
[contract](../../CONTRACT.md). The editor keeps a working-copy draft and colors
the Ruby source while you type. The shared core manages revisions and decides
which action each example offers. Source and output can be selected and copied.
Example output becomes visible when the operation completes.

## Build and test

From the repository root, select Ruby 3.4 or newer and have Rust 1.100.1
available through rustup. Use that Ruby for both commands.

```sh
ruby spec/verify_learn_gpui.rb
ruby packages/rustyruby-learn/ui/gpui/build.rb
```

The macOS bundle appears under `target/learn-edit-gpui-verification`. Set
`LEARN_GPUI_TARGET_DIR` to reuse Cargo build artifacts. For a standalone
executable, `rustyrb build --plugin` can load
`packages/rustyruby-learn/rustyruby/bindings/learn_gpui.rb` for the same app
declaration.

## Launch with the shared core

Start from the configured Ruby environment that already runs your `rustyrb`
launcher. With RVM, select the intended Ruby and gemset first so `GEM_HOME`
and `GEM_PATH` are inherited. Invoke the bundle executable directly to use
the shell's configured environment.

```sh
APP="$PWD/target/learn-edit-gpui-verification/RustyRuby Examples.app"
ROOT="$PWD/packages/rustyruby-learn"
CORE=/absolute/path/to/shared/v2/learn-core
RUSTYRB=/absolute/path/to/configured/rustyrb
WORKSPACE="$(mktemp -d /tmp/rustyruby-gpui-check.XXXXXXXX)"

RUBY="$(command -v ruby)"
export PATH="$(dirname "$RUBY"):$PATH"

"$APP/Contents/MacOS/LearnBrowser" \
  --core "$CORE" --root "$ROOT" --rustyrb "$RUSTYRB" --workspace "$WORKSPACE"
```

Add `--university` to open **RustyRuby University**. The core supplies five
ordered lessons, hints, and saved progress. The next incomplete step opens on
launch. Verify a step to record completion, then use **Continue** to open the
next recommended step. Reset only replaces the current source; it keeps course
completion. The regular launch remains the examples browser.

Use the same core executable and workspace for terminal and desktop. Omitting
`--workspace` uses `$XDG_DATA_HOME/rustyruby/examples` or
`~/.local/share/rustyruby/examples`. To run the adapter's headless checks with
the shared core, export `LEARN_CORE="$CORE"`, `LEARN_ROOT="$ROOT"`, and
`LEARN_RUSTYRB="$RUSTYRB"` before running the test command. Those checks create
their own temporary workspaces.

Select a program and edit its working copy. Save writes the draft. Run first
saves and then runs that saved revision. The spec offers **Run specs** and the
Hello exercise offers **Verify exercise**. Expected and actual output show
line endings as `\n`. A conflict preserves the draft and offers recovery
through **Reload**. **Reset** asks before replacing the working copy.

In Examples and University, **Show Rust** opens the generated Rust beside the
Ruby source. You can scroll, select, and copy it. **Refresh** generates Rust from
the current draft, including unsaved edits. Edits clear the previous result,
and opening another example or lesson closes the pane. **Hide** restores the
full-width Ruby editor. Compiler diagnostics appear in the Rust pane.

Move the caret in Ruby to reveal the corresponding Rust block. Click a Rust
line to reveal the Ruby line that generated it. Highlights leave the editor
selections intact. Compiler-generated Rust without a Ruby source line has no
highlight.

Command-S saves and Command-R runs the selected action. Command-Q or normal
window close prompts about unsaved edits. During a job, **Stop** asks the core
to stop it. Quitting during a job waits for the core and both output streams.
Wait for the window to close before discarding the temporary workspace.
