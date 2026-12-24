# Herdr terminal in RustyRuby

This experiment embeds [gpui-terminal](https://github.com/pilgrimagesoftware/gpui-terminal/tree/bcdf048a6dc94365fc917cf66aac31b52f4f3544)
in a GPUI Kit window. A Herdr process owns the PTY. Changing the view or
dropping its last handle disconnects the local client and leaves the PTY
alive. The comparison uses the same Herdr server protocol as Red Leader.

[Interactive results](results/index.html) · [Measurement notes](RESULTS.md)

## Run the standalone desktop

On an Apple Silicon Mac, select Ruby 3.4+ and install the pinned Rust
toolchain, the Apple developer tools and Herdr Core. From this directory:

```sh
./run test
./run demo
```

The demo creates a separate Herdr server with a real interactive shell.
It uses a temporary home and working directory, deleted on window close.
It runs with your normal permissions. Do not save work there. To view a
terminal already owned by a named local Herdr server, use
`./run attach SESSION ADDRESS`. That view can send input and change the
terminal size. Use only a terminal you intend to control.

## Reuse

The Ruby entry point in [app.rb](app.rb) declares the window title, font,
point size and initial grid size.

```ruby
terminal_window "Herdr · GPUI", "Menlo", 13, 80, 32
```

[build.rb](build.rb) registers a local compiler conversion and emits the
Rust entry point into src/main.rs. The conversion is local to this example.
The integration uses the following layers:

* [src/lib.rs](src/lib.rs) implements the library's Transport interface.
  It invokes hc with explicit arguments, negotiates framed I/O, handles
  output credit, resize and input, and detaches on drop. It never sends
  terminal.kill.
* [src/embed.rs](src/embed.rs) creates a GPUI entity. Another Rust or
  RustyRuby desktop adapter can depend on this directory as a Cargo path
  dependency and retain that entity. Both hosts must resolve the same GPUI.
* [src/window.rs](src/window.rs) hosts the view. The benchmark mode adds
  a three-entry cache and a paint marker. [src/probe.rs](src/probe.rs)
  contains the synthetic driver.
* gpui-terminal provides drawing, key handling, selection, paste and mouse
  handling. Its local PTY feature is off. Alacritty parses terminal output.

For a host with a GPUI application context, construct once, then render
`div().size_full().child(pane.clone())` as needed.

```rust
let pane = herdr_terminal::embed::terminal_view(
    session, address,
    gpui_terminal::GridSize { columns: 80, rows: 32 },
    gpui_terminal::TerminalStyle::new("Menlo", gpui_kit::px(13.0)),
    cx,
)?;
```

This is a reusable experimental adapter. Installing a packaged RustyRuby
desktop component would also require a component manifest, a general
embedding API in the application DSL and validation in other applications.
There is no change to the Red Leader default renderer.

## Limits

* There is no enclosing StreamWeaver workspace in the GPUI demo. Focus
  handoff, overlaid dialogs and coexistence with a webview need another test.
* The pinned library maps Shift-Return to ordinary Return. Red Leader uses
  CSI-u for a newline in Claude. Verify real IME input, Option-as-Meta,
  joined glyphs, ligatures, accessibility, shortcuts and links before
  attempting a substitution.
* Attachment completes asynchronously. This example reports stream errors
  to stderr. A product host needs reconnect UI, handling for queue saturation
  and a visible response to TerminalEvent::TransportFailed. The adapter
  intentionally leaves clipboard and other requests from programs to the host.
* The integration test talks to a real disposable PTY, sends accented text,
  resizes, detaches twice and checks the original PID. It exercises the
  transport independently of physical keyboard input.

## Replay the comparison

Build Red Leader first, from the repository root. Ensure the Git objects
for main at 5570895 and PR #6 at fc1987e exist locally. If necessary fetch
the review branch with `git fetch origin pull/6/head`. Both snapshots are
read from Git into private temporary directories. You can override
WEB_VIEWER if you have a separate compatible Red Leader shell. BUILD_RUBY
and SW_RUBY work as in Red Leader.

Run `./run compare` from this directory with the display awake. This opens
many temporary windows, one at a time. The windows drive themselves.
Avoid input and other intensive work until they finish. The run can take
15–30 minutes. It uses no model accounts, personal journals or Cultiv
configuration. Use a fresh OUTPUT directory for a new test or set OUTPUT
to a partial run directory to retry missing cells. Results include
per-run JSON and an offline HTML report. The report requires three
completed rows per configuration.

To rebuild the checked-in report only, run `python3 bench/report.py`.
To probe the PR's batching routine alone, point
`ruby bench/fragments.rb PATH` at a checkout's examples/chat_canvas directory
on fc1987e. That routine is private and version-specific.

Set `EXTRA_CHECKS=1` on the compare command for the additional PR #6
close sweep and the isolated batching test. The sweep closes only the
80 test terminals its private Herdr server created.
