# Build Red Leader from RustyRuby

Upgrading from RustyCanvas? Close its viewer, pull main and run
`bin/redleader`. This rename needs no dependency reinstall. The previous
launcher, configuration paths, MCP tool names and local session IDs
remain valid. Set `REDLEADER_CONFIG` to override `RUSTYCANVAS_CONFIG`.

Use the RustyRuby checkout on an Apple Silicon Mac. Select Ruby 3.4 or
newer with your normal Ruby manager. The build uses the compiler in this
repository. Start at the repository root.

```sh
bin/redleader doctor
bin/redleader install
bin/redleader test
bin/redleader --fixture
bin/redleader .
```

**Doctor** reports missing tools and exits nonzero if the default Claude
workspace needs setup. It never starts an installer. **Install** prompts
for each missing dependency, checks again, then builds the app. Declining
a component leaves it listed as missing. Repeating install reuses existing
tools and rebuilds. Use `install --yes` only when you intend to accept all
the listed installs. First builds need GitHub, crates.io and RubyGems.
After pulling changes, rerun install if dependency pins changed.

* macOS may open the Command Line Tools installer. Finish that and rerun.
* RustyRuby checks Rust and Cargo. A missing Rust toolchain can be installed
  with rustup using the minimal profile pinned in rust-toolchain.toml.
  The launcher includes the user Cargo and local bin directories on PATH.
* The build downloads a pinned [libghostty-vt](webkit/fetch_ghostty.rb) once
  into .build/ghostty-vt. The terminal is built on it, so a failed download
  stops the build. To upgrade, change the version and checksum in that file.
* Runtime gems live in the ignored .build/gems tree per Ruby ABI.
  For each [pinned version](source_gems.rb), install checks RubyGems
  first. If a version is unpublished, it builds that gem at the pinned
  Git revision without rewriting the version. This also works while only
  one gem is published. The installer reports each source it selects.
  Network errors and checksum mismatches stop installation. The older
  public StreamWeaver 0.3.2 lacks the fragment renderer.
* On older Apple clang with a Ruby built using C23, native gems may
  require Homebrew LLVM or a Ruby built with the current Xcode tools.
* The optional installer steps use the official [Herdr Core installer](https://github.com/herdrdev/herdr-core)
  and [Claude Code installer](https://code.claude.com/docs/en/setup).
  The app never logs you in. Use your own account and review project trust
  prompts in the CLI. No Cultiv, Kiln or npm setup is required by the app.
  Individual CLI installations may have their own requirements.

## Spotlight and updates

On Apple Silicon macOS, run `bin/redleader install` once from the
checkout you want Spotlight to use. The installer builds a per-user
`~/Applications/Red Leader.app` with the winged ruby icon. Use
`bin/redleader install --no-launcher` to leave the launcher untouched.
Doctor never installs it. A different app with the same filename is
left alone.

Run `git pull` in that checkout. Quit the viewer and open Red Leader
from Spotlight. The first launch after a commit change rebuilds the
native programs. Further launches reuse them. Opening an existing viewer
brings it forward. Quitting the viewer leaves the terminal processes
running. For uncommitted native edits, run `bin/redleader build`.

The launcher records the checkout path, compiler and runtime Ruby paths,
tool search path and selected configuration paths. It never pulls Git
changes or runs the interactive installer. Rerun install if you move the
checkout, switch Rubies, update dependency pins or change the launcher
itself. Installing from another checkout redirects Spotlight there.
A failed launch offers the log in `~/Library/Logs/Red Leader/launcher.log`.

## Linux path check

The desktop still requires AppKit, WKWebView and macOS process isolation.
On Linux, run `ruby examples/chat_canvas/platform_test.rb` with Ruby and
Minitest. The Apple-only app collision test skips there. Run
`bin/redleader doctor` to see the selected session path and the expected
unsupported-platform result. Neither doctor nor install makes changes
on Linux.

Linux defaults are `~/.local/share/redleader/sessions`,
`~/.local/state/redleader/logs` and `~/.config/redleader/config.yml`.
Absolute XDG_DATA_HOME, XDG_STATE_HOME and XDG_CONFIG_HOME override
the corresponding roots. Existing `rustycanvas/config.yml` takes
precedence to preserve user settings. Mac session paths stay unchanged.

## Try one real session

From the repo root use `bin/redleader /path/to/project`. With no path
it restores the last live tab. Use New tab to choose Claude Code, Codex, Pi or
a plain interactive shell. Close the viewer and launch again to reattach
to living terminals. Exit a process inside its terminal to stop it.

Ask the agent to compare two options in a chart and ask which to pursue.
Check for a brief and a question in Session Tabs, and a real chart in
Working Canvas. Answer in Decide or in chat, then inspect Decided and Trail.
Try a second prompt that changes the chart. Report the CLI version, what
you expected and which surface diverged. Use synthetic data. The journal
stores plaintext locally and the renderer is experimental.

| Command | Behavior |
| --- | --- |
| `bin/redleader --shell .` | Opens the interactive shell in this folder. No model, canvas hooks or approval bridge. |
| `bin/redleader --pi .` | Experimental Pi tab. Requires a Pi installation with session-scoped MCP registration, plus your own configured provider. |
| `bin/redleader --codex .` | Codex CLI in the current project with its own Session Tabs and Working Canvas. Sign in with ChatGPT using `codex login` first. |
| `bin/redleader --codex-chat` | Standalone structured chat experiment with project tools disabled. |
| `bin/redleader build` | Recompile without opening a window. |
| `CANVAS_SMOKE=1 bin/redleader --fixture` | Exercise decisions, diagrams and canvas revisions in WebKit without an account. |
| `ruby -EUTF-8 -r ./examples/chat_canvas/activate examples/chat_canvas/pi_smoke.rb` | Run the real Pi CLI with a temporary home and local model fixture. |

Pi's extension loads only for that process. It supplies the shared canvas
guide, registers the two existing MCP tools, and reports prompts and completed
turns. A Pi server named rustycanvas in an existing MCP config can override
the registered server. Starting a CLI inside a plain shell does not inject
the integration. Codex and Pi are optional. The doctor reports their paths.

See [the workspace guide](hosted/README.md) for persistence, shortcuts and
the optional user config. The application ignores project config files.


## Releasing the dependencies

Publish SlimGraphR 0.30.0 before StreamWeaver 0.4.0. The SHA-256 values
in source_gems.rb identify the reviewed .gem files. If either package is
rebuilt, verify the replacement, update its checksum and rerun the native
fixture before distributing it. Never reuse a version for different code.
Existing installations keep their verified local copy until the pins change.
After publication, check a fresh checkout for two verified RubyGems releases
and run the same smoke test. No account setup or package publication is
performed by the installer.
