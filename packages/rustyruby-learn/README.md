# RustyRuby examples browser

Edit and run Ruby examples in a terminal or native macOS window. Both
shells highlight Ruby syntax as you type. Their shared controller is compiled
from `core.rb` with RustyRuby.

With the compiler installed, use `rustyrb setup --profile learn` for the
terminal browser and, on macOS, desktop support. For terminal only, use
`rustyrb setup --with learn`. The desktop browser needs `rustyruby-gpui`.

## RustyRuby University

The course borrows its step-by-step format from
[StreamWeaver University](https://github.com/fkchang/stream_weaver#quick-start).
There, `streamweaver get-started` guides you through live interface demos.
Here, you edit Ruby and verify the output of your compiled program.

Start the **Getting Started** course in either interface. The two commands
share the same five steps, saved source files and progress.

```sh
bin/rustyrb university
bin/rustyrb university --ui desktop
```

Each step explains why the idea matters and gives you a small program to
change. Verify the starter first to see how its output differs from the goal.
Edit the code and verify again. A passing check marks that step complete.
You can revisit finished steps or jump ahead.

In the terminal, press **h** for a hint, **Tab** to edit, **Esc** to leave
the editor, **v** to verify and **n** to continue. Use **Page Up** and
**Page Down** to scroll lesson text. On macOS, use **Reveal hint**,
**Verify** and **Continue**.

On the next launch, the course opens the first unfinished step. Restoring
starter code lets you practice again and keeps the credit you earned.
For an independent run, use a new directory with `--workspace PATH`.
The command `rustyrb tutorial` is an alias for `rustyrb university`.

## Open the browser

Select Ruby 3.4 or newer and run from the repository root.

```sh
ruby bin/rustyrb examples
ruby bin/rustyrb examples --ui desktop
ruby bin/rustyrb examples --workspace "$PWD/learner copies"
```

Under **Ruby idioms**, run **Look up the crew** to try `Hash#dig`, `&.` and
`||` together. **Missing or false?** shows how to preserve false and zero.

**Crew roll call** combines `filter_map` with nested lookups and compares
`compact` with in-place `compact!`.

In [Build a crew badge](examples/crew_badge_settings.rb), change the access
override from `nil` to `"Gallery"` and run again. Watch how `compact` and
`slice` determine which fields appear and in what order.

In [Choose a standby](examples/crew_standby.rb), change the driver’s hours
from zero to a missing entry by renaming the key to `:scout`. Run again to
see when `||=` supplies eight hours.

In [Scan crew badges](examples/crew_badge_scan.rb), change `OPS-002` to
`OPS-ABC` and run again. Compare which badges `scan` finds and which numbers
`gsub` masks. The first run may need Cargo to download the regex crate.

In [Check in the crew](examples/crew_pipeline.rb), compare the order of the
names in the array returned by `tap` with the sorted string returned by `then`.
In [Update a shift](examples/crew_shift.rb), change the hours inside `tap`.
Both references see the edit. Look for how often “Printing badge” appears
when the program asks for the badge twice.

Try [Manage the crew queue](examples/crew_queue.rb) and
[Update shift hours](examples/crew_changes.rb) to see changes through
two names for the same collection. In the second example, change `merge!`
to `merge` and predict which names and hours the program will print.

In [Hand over the controls](examples/crew_handoff.rb), add another stop
before the vault. What lands in `*stops`? In [Decode a crew signal](examples/crew_signals.rb),
try `["hold", "Waiting for the pilot"]` as the signal and change the hours
from 45 to 40 to see which branches run.

In [Walk the route](examples/crew_rounds.rb), add another `yield` and see
how it changes both the count and the final door. In
[Pass the badge formatter](examples/crew_pass.rb), change the block at
the call site to print a different badge without editing either helper.

In [Plan crew pickups](examples/crew_batches.rb), compare the teams from
`each_slice(2)` with the overlapping pairs from `each_cons(2)`. In
[Report by department](examples/crew_totals.rb), move Nora to Engineering
and see how the department totals and roll call change.

Both shells share `$XDG_DATA_HOME/rustyruby/examples` when `XDG_DATA_HOME` is an
absolute path. Otherwise they use `~/.local/share/rustyruby/examples`. Use
`--workspace PATH` to choose your own directory. Relative paths resolve from
the launch directory.

Opening an example creates a learner copy as needed. **Save** writes the
draft to that copy. **Reset** restores that copy to the shipped version. If
another window saves first, the browser keeps your draft so you can recover
it before reloading.

- **Run** compiles the selected program and shows its output.
- **Run specs** runs Ruby assertions against compiled code.
- **Verify exercise** checks the greeting exercise against its expected output.

Each action saves the draft before compiling a snapshot of that revision.
**Stop** cancels an active job. Closing the browser during a job requests
Stop and waits for the job to finish.

The launcher builds on first use and caches each native artifact by its
inputs. `--build-only` prints `CORE`, `UI`, `ROOT`, `RUSTYRB`, and `WORKSPACE`
without opening a window or creating learner copies. `--rebuild` refreshes
the cache under `$XDG_CACHE_HOME/rustyruby/examples` or
`~/.cache/rustyruby/examples`. Set `R2R_LEARN_CACHE` to override it.

Desktop builds require Rust 1.100.1. The launcher preserves the selected
Ruby and gem environment and uses the available Rust tools. It reports
missing tools without installing them.

To use the optional local gem, run `gem build rustyruby-learn.gemspec` in
this package directory. Once the gem and its dependencies are installed
alongside `rustyruby`, run `rustyrb examples` or `rustyrb examples --ui desktop`.

## Choose an example

Both interfaces use the same catalog. Scroll the desktop sidebar or use
**↑** and **↓** in the terminal. Press **[** or **]** in the terminal
browser to jump between categories.

| Category | What to try |
| --- | --- |
| Start here | Run Hello, transform a collection, read a passing spec, then fix the greeting exercise. |
| Everyday Ruby | Aggregate a collection, distinguish a missing value from `false` and `0`, handle a failed result, and map work in parallel. |
| Rust interop | Test a Rust function with Ruby's `describe` and `it`, then call a Rust crate directly. |
| Ruby idioms | Clean up names, rank scores, count shifts, step through ranges, try `case` and `loop`, experiment with method arguments and structs, and [format vault labels](examples/vault_labels.rb). |

For a first exercise, select **Hello greeting exercise** and verify it before
editing. Compare the expected greeting with the actual output, change the
string to `Hello, RustyRuby!`, then verify again.

In **Ruby idioms**, open [Crew manifest](examples/crew_manifest.rb).
Run it, then add a third name to `crew` and run it again. Watch how the
last pair changes from `[21, nil]` to a staffed vault.

In [Numeric helpers](examples/safe_dial.rb), try moving the reading past
the target. In [Dates and durations](examples/shift_clock.rb), change
2024 to 2025 and compare the date of the next shift.

Three more experiments in **Ruby idioms**:

- [Draw a crew](examples/crew_draw.rb). Run it twice with the same seed,
  then change the seed. Check that each lookout appears only once.
- [Sets and guest lists](examples/guest_list.rb). Add Rusty a second time
  and see what happens to the count.
- [Settings to JSON](examples/dispatch_note.rb). Start the browser with
  `RUSTYRB_CREW_CITY=Reno bin/rustyrb examples` to override the default city.

Try [Read and write a log](examples/vault_log.rb) to see how a program
handles end of input. The browser runs the example with closed stdin, so
it prints `Lookout: unassigned`. From the checkout, try
`echo Rusty | bin/rustyrb run examples/programs/vault_log.rb` to supply a name.
The example only writes a file if you pass a destination on the command line.

For a second experiment, open [the Rust function spec](examples/raw_spec.rb)
and change the expected value from 42 to 43. **Run specs** shows which
assertion failed. The [bundled binding](examples/lessons_plugin.rb) contains
the Rust function and exposes the [itoa example](examples/interop.rb) to the
crate. The first run may need Cargo to download the crate.

## Compare Ruby with generated Rust

In Examples or University, open **Show Rust** to compare the editable
Ruby draft with a read-only Rust preview. You can experiment without
saving the draft, running the program or changing your course progress.
Move the Ruby cursor onto a statement to highlight the Rust it generated.
One statement can span several Rust lines. Move through the Rust pane to
see which Ruby statement produced a line. Navigation uses the current
preview and does not call the compiler again.

The mapping follows statement origins. A blank line, a comment, a
continuation line or a generated runtime helper may have no match.
After an edit, refresh the preview to restore the links. If the
compiler rejects the draft, the pane shows the Ruby diagnostic instead.

Try [Look up the crew](examples/crew_directory.rb). Move to the `driver`
assignment on Ruby line 3 and look for the highlighted Rust `.map(`
calls that implement Ruby's `&.`. Remove
`&.upcase` from the driver's lookup and refresh. Compare the two lookups.
Run the example when you want to see the difference in its output.

On desktop, choose **Show Rust** beside the Ruby editor. Click a generated
Rust line to highlight its Ruby origin. Use **Refresh**
after an edit or **Hide** to return to one editor. On narrow windows the
Rust pane appears below Ruby.

In the terminal browser, **g** shows or hides Rust and **G** refreshes it.
Press **Tab** to move the Ruby cursor. Press **Esc** to return to browser
mode, then use **j/k** to move through Rust, **J/K** to page and **←/→** to pan.

The preview uses `rustyrb emit --pretty`, which formats the generated code
with `rustfmt` when available. Use `rustyrb emit --test --pretty FILE.rb`
for a spec. The browser limits previews to 64 KiB. Use the CLI for larger
files or omit `--pretty` to see the compiler's original formatting.

## Desktop shortcuts

Use **⌘S** to save, **⌘R** to run the selected action and **⌘F** to search.
The Edit menu includes Undo, Redo, Cut, Copy, Paste and Select All.
On macOS, **Ctrl-K** cuts to the end of the line and **Ctrl-Y** restores
that text. **⌘V** still pastes from the system clipboard.

To try the extra Emacs shortcuts in the source editor, launch with
`RUSTYRB_LEARN_KEYMAP=emacs ruby bin/rustyrb examples --ui desktop`.

## Terminal shortcuts

Press **Tab** or **e** to edit. While editing, **Tab** indents and **Esc**
returns to the browser. In the browser, **r** or **Enter** saves your changes
and runs the selected action.

If the terminal clears part of the screen, press **Ctrl-L** to redraw it
without changing your draft. **Cmd-R** runs code in the desktop app, but
your terminal may handle that shortcut itself.

- To start over after a run, press **x**, then **y**. This replaces your saved
  copy and any unsaved edits with the original example.
- To read the latest saved copy from disk, press **l** (lowercase L). Confirm
  if you have unsaved edits. This also picks up changes from the desktop app.

While editing, these Readline-style shortcuts work alongside the arrow keys.

| Keys | Action |
| --- | --- |
| Ctrl-A / Ctrl-E | Move to the start or end of the line |
| Ctrl-B / Ctrl-F | Move back or forward one character |
| Ctrl-P / Ctrl-N | Move up or down one line |
| Ctrl-D | Delete the character under the cursor |
| Ctrl-K / Ctrl-U | Cut to the end or start of the line |
| Ctrl-W | Cut the previous word |
| Ctrl-Y | Paste the last cut |
| Ctrl-S | Save the working copy |

If you use tmux with its default prefix, press **Ctrl-B** twice to send
one Ctrl-B to the editor.

## Add an example

1. Put a self-contained Ruby file in [examples](examples). For a Ruby idiom,
   link `examples/programs/NAME.rb` at the repository root to that file and
   use the filename stem with underscores changed to hyphens as the catalog
   ID. This keeps the CLI and both browsers on the same source. Each run compiles
   a snapshot in the learner workspace, so avoid relative imports.
2. Add a row to the catalog in [core.rb](core.rb). Copy a row of the same
   kind, give it a unique ID and filename, and place it with its category.
   For an exercise, include the instruction and exact expected output,
   including the final newline.
3. Reopen the browser and run the example. Both interfaces read the same
   catalog. Keep existing filenames stable so learners retain their edits.

## Inspect the native protocol

The [v2 contract](CONTRACT.md) defines each record and argument. The following
session builds the core with both plugins, opens a copy, saves a new revision,
and runs it. Run it from the repository root with Ruby 3.4 or newer selected.

```sh
(
  set -e
  scratch=$(mktemp -d)
  trap 'rm -rf -- "$scratch"' EXIT
  export TMPDIR="$scratch"
  RUSTYRB="$PWD/bin/rustyrb"
  PACKAGE="$PWD/packages/rustyruby-learn"
  CORE="$scratch/learn-core"
  WORKSPACE="$scratch/workspace"
  WORKSPACE_PLUGIN="$PACKAGE/rustyruby/bindings/learn_workspace.rb"

  ruby "$RUSTYRB" build \
    --plugin "$PWD/packages/rustyruby-process-stream/rustyruby/bindings/process_stream.rb" \
    --plugin "$WORKSPACE_PLUGIN" "$PACKAGE/core.rb" --out "$CORE"

  "$CORE" catalog "$PACKAGE" '' "$RUSTYRB" "$WORKSPACE" '' '' ''
  opened=$("$CORE" open "$PACKAGE" hello "$RUSTYRB" "$WORKSPACE" '' '' '')
  revision=$(printf '%s\n' "$opened" | awk -F '\t' '$1 == "revision" {print $2}')
  printf '%s\n' 'puts "Hello from my learner copy!"' > "$scratch/draft.rb"
  saved=$("$CORE" save "$PACKAGE" hello "$RUSTYRB" "$WORKSPACE" "$revision" "$scratch/draft.rb" '')
  revision=$(printf '%s\n' "$saved" | awk -F '\t' '$1 == "saved" {print $2}')

  cat > "$scratch/token.rb" <<'RUBY'
rust_import "base64::LearnWorkspace", as: :LearnWorkspace
puts LearnWorkspace.create_stop_token
RUBY
  ruby "$RUSTYRB" build --plugin "$WORKSPACE_PLUGIN" "$scratch/token.rb" --out "$scratch/token"
  token=$("$scratch/token")
  "$CORE" run "$PACKAGE" hello "$RUSTYRB" "$WORKSPACE" "$revision" '' "$token"
)
```

The first response record is `version 2` with a tab between the fields. A
successful job ends in `result`, `passed`, and exit code `0`. Ruby runs the
compiler tooling. The controller and the example execute as native binaries.
For a direct launch, keep the selected Ruby's executable directory on `PATH`
so the compiler launcher's shebang can resolve it.

## Targeted verification

Run `ruby spec/verify_learn_core.rb` from the repository root to verify core
protocol, editing, revisions, cancellation, and exercise output. The macOS
launcher check `ruby spec/verify_learn_launch.rb` exercises workspace
resolution, the build cache, native shell artifacts, and local gem
installation. Both use disposable learner workspaces.

Run `ruby spec/verify_learn_lessons.rb` to check the runnable lessons and Ruby idioms.
Set `LEARN_LESSONS_CORE` to the `CORE` path printed by `--build-only` to
also check each example through the browser's native controller.
