# Red Leader · 0.1.0.pre.1

[Build from source](CONTRIBUTING.md) · [Roadmap](ROADMAP.md) · [Ruby to RustyRuby progress](PROGRESS.md) · [Install the Apple Silicon preview](INSTALL.md) · [Local configuration](config.example.yml)

On Apple Silicon Macs, `bin/redleader install` also installs the
[Spotlight launcher](CONTRIBUTING.md#spotlight-and-updates). Reopen the
viewer after a pull to pick up the latest checkout.

Already running RustyCanvas? Pull main and run `bin/redleader` without a
project argument to reconnect. The old `bin/rustycanvas` command still works.
Both use the same local layout, History, configuration and terminal server.
Close the old viewer first. Your agents can stay running.

Press **⌘⇧F** once to move between panels. Tab or use the arrows to
highlight a destination, then press Return. Escape cancels. Click **Keyboard
Help** in the bottom bar or press **⌘/** for the
[keyboard guide](hosted/README.md#keyboard-navigation).

Use **Browser** (⌘L) to open a local HTTP app for the current session.
**Go** opens the typed address and **Refresh** reloads the current page.
Choose **Annotate**, select an element and review your comments before sending.
Start a fresh agent tab for the new browser tools. Existing agents keep the
tools they started with. Try the [two-app demo](browser_lab/README.md) to
switch between projects without touching your regular workspace.

Open [Fleet](hosted/README.md#fleet) to browse projects on a sector map
or search the flight board. No external account or plugin is needed.

The repository command `bin/redleader` and the gem open the hosted workspace.
Choose **New tab → Codex** or run `bin/redleader --codex .` for Codex CLI
inside the workspace. Use `bin/redleader --codex-chat` for the standalone
structured chat experiment described below. The low-level `examples/chat_canvas/run` script retains its original Codex default.
The rest of this page describes the Codex mode and the developer build.

[Close, find and resume](hosted/README.md#close-find-and-resume) · [Agent workspaces and Jump](hosted/README.md) · [Design direction](direction.html) · [StreamWeaver source](direction.rb)

The design note records what real use taught us and which experiments can wait.
Regenerate it with `streamweaver export direction.rb -o direction.html` and remove
the optional Google Fonts link tags for an offline copy.

Run `examples/chat_canvas/run` from the checkout root on this Mac. Close the
previous instance before reopening. One live workspace per user. To try the UI
without contacting OpenAI, use `examples/chat_canvas/run --fixture`. The offline
fixture has two scripted replies and a calculator, independent of what you type.

## Try it

1. Ask “Explain StreamWeaver in two tabs with Mermaid diagrams for architecture
   and timing. Ask me which one to expand.” Click both diagram tabs.
2. Answer in **Decide**. Optionally add a note. **Send answer** records one
   answer and starts a turn. **Send all answers** submits all visible choices
   including untouched recommendations. Merely leaving them selected does nothing.
3. Ask “Keep those tabs and add a third with a price calculator. Use quantity
   and price text fields, a Calculate button, and show the total.”
   Local form submissions run the existing Ruby fragment with fresh input.
   They never invoke the model. Only the latest input values and button label
   are available to a rerender. Field edits are temporary.
4. Use **Artifacts** to inspect earlier versions and **Ruby** to read the
   selected revision. Prompts always modify the newest revision. Drag the
   dividers or use **Expand**. Close the window and relaunch to see the saved
   conversation, tabs and latest successful canvas.

## Reading progress

The strip above the composer shows sign-in, CLI startup, waiting for a reply
and rendering, with elapsed time. Waiting starts on the CLI turn-start event.
After 20 seconds the extra hint describes the local service connection. It
cannot tell whether remote inference is making progress. A lost connection
shows a separate reconnecting warning. The last completed turn duration is
shown in the chat header when there are no outstanding decisions. The CLI
reply timeout is 150 seconds, separate from sign-in and rendering.

## What runs where

* RustyRuby compiles app.rb via a local program_entry conversion and the
  repository Cargo writer to the GPUI Kit 0.13 shell. window.rs and the local
  webkit crate attach an AppKit WKWebView. The unsafe NSView access stays
  outside generated code. RustyRuby separately compiles turn.rb into a
  release-mode native JSONL reader. The Codex output pipe feeds it directly.
* Ruby runs the loopback WEBrick service, Codex process, local journal and
  isolated StreamWeaver renderer. The workspace uses local HTML/CSS and
  JavaScript inside WebKit. The six tabs are host-owned views of events.
  They do not depend on a hand-maintained document or a background agent.
* agent.rb checks official Codex ChatGPT sign-in before every request.
  It uses ephemeral read-only codex exec, an environment allowlist without API
  keys, an empty working directory, user config ignored and tools disabled.
  Each request includes the new message, up to 24 preceding messages, the
  latest brief, pending decisions, 12 recent decisions and the latest DSL.
  This gives conversational continuity without a persistent Codex CLI thread.
  Replies arrive as complete turns. Brief, findings and decisions depend on
  the model's interpretation. The host records changes, answers, artifacts,
  chat and source links. A separate after-turn inference is unnecessary.
* journal.rb includes the incremental reader adapted from Kiln and a
  compatible single-writer session log. The Codex log is plaintext at
  `~/Library/Application Support/RustyRuby Canvas/sessions/workspace.jsonl`.
  The app recognizes interruption, without resending the turn. Fixture and
  smoke modes use temporary directories. Use synthetic content only.
* The app gives the model the loopback page address and requests a full
  StreamWeaver fragment for a new or revised canvas. The session envelope
  in layout.json describes the reply and tab data. It does not enumerate
  allowed widget trees. The DSL is limited to 20,000 characters.
* isolate.rb preloads render_ui.rb, StreamWeaver and dependencies.
  macOS sandbox_init must succeed **before** the renderer runs. It denies
  by default, allows library reads and some runtime path metadata, and runs
  without user environment secrets. Rendering has CPU, time and output limits.
  The parent removes active markup and untrusted scripts. A separate opaque
  sandboxed iframe uses only nonce-authorized local scripts, including
  vendored Mermaid 11.17.1 and npm-pinned Chart.js. WK navigation
  permits the workspace and its own view only. The sole production frame
  action asks the parent to rerender the selected revision with scalar inputs.
  This is a Mac experiment, not an audited hostile-code sandbox. There is no
  hard memory ceiling. A new macOS runtime may change sandbox behavior.
* The DSL supports Ruby composition. The browser implements local behavior
  for tabs, Mermaid, charts, collapsibles, table sorting and flat named form
  inputs. It does not run arbitrary Alpine expressions, external assets,
  generated JS, full server routes, or privileged callbacks. Unsupported
  markup can be stripped. Check actual rendering rather than trusting the
  model's description. Server render failure leaves the last good canvas.

## Dependencies and checks

The source build uses Xcode tools, the pinned Rust toolchain, and the
RustyRuby compiler checkout with Ruby 3.4+. The launcher resolves Ruby from
PATH. Set BUILD_RUBY or SW_RUBY to a specific executable to use different
build and runtime Rubies. Use SW_ROOT for a StreamWeaver development tree
or install the preview gem. Runtime dependencies are declared in package.rb.
There is no Kiln, npm or Cultiv prerequisite. Browser assets and license files
are in vendor/assets. package-lock.json records the xterm and Chart.js versions.

### Private preview build

Run the following on Apple Silicon from this directory.

```sh
ruby candidates.rb
./run --build-only
ruby package.rb
```

The candidates script stages the pinned sources in a temporary directory.
It prepares local artifacts only. Use a clean Ruby gem home, install the
three .build/preview gems and their dependencies, then use
`ruby kit.rb /path/to/isolated/gems/cache` to build the offline archive.
The script rejects extraneous gems and checks the preview builds against
installed artifacts. Recheck the zip using [the install instructions](INSTALL.md)
in another empty environment.

From this directory run

```sh
CANVAS_SMOKE=1 ./run --fixture
ruby -EUTF-8 -I. -e 'Dir["*test.rb"].each { |f| require_relative f }'
CANVAS_SMOKE=1 ./run
uv run --no-project --with tiktoken measure.py
```

The live smoke uses two ChatGPT turns. It exercises the embedded WKWebView
with fixed prompts, checks diagrams in separate tabs, sends a decision and
checks revision count. The fixture additionally tests local calculation.
The benchmark is optional.
