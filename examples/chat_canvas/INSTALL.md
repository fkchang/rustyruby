# RustyCanvas · Apple Silicon preview 0.1.0.pre.1

This private developer build was tested on macOS 14.6.1 with arm64 Ruby 3.3.5,
Herdr Core 0.1.23 and Claude Code 2.1.356. Use a Ruby 3.3 environment with
Xcode Command Line Tools available for native Ruby extensions. A fresh gemset
is recommended. RubyGems installs the executable for the Ruby you choose.
With a shim manager, rehash if needed.

From the unzipped folder, verify the files, install from the local gem set
and try the offline demo.

```sh
shasum -a 256 -c SHA256SUMS
gem install --local --no-document ./rustycanvas-*.gem
rustycanvas --fixture
```

Click the sample prompt, send it, switch between the diagrams, and answer
the question. The second revision should appear without rebuilding.
Close the demo window. To run the same checks automatically, use
`CANVAS_SMOKE=1 rustycanvas --fixture`. Only the demo uses scripted replies.

For a real project, use the installer to check for Herdr Core and Claude Code. Both
`hc` and `claude` must be on PATH. Use your own Claude account. From your
project directory, run the following.

```sh
rustycanvas doctor
rustycanvas install
hc --version
claude --version
rustycanvas .
```

Claude may ask for first-run setup or project trust. Try asking it to draw
a color chart and ask which color to highlight. Reply in ordinary chat.
Check Decided and the working canvas. If an older card lingers, use
**Already answered** to close it locally. The title bar icons toggle the
two sidebars. Click a section heading to fold it, or Expand to focus it.

Closing the viewer leaves the terminal running. Launch `rustycanvas` again
to reattach. Exit Claude inside its terminal when you want it to stop.
Choose Codex in New tab or run `rustycanvas --codex .` to open a Codex CLI tab
with both panels in this workspace. Sign in using ChatGPT via `codex login`.
The earlier standalone experiment remains available as `--codex-chat`.

The kit includes StreamWeaver, SlimGraphR, local JavaScript assets and the
compiled RustyRuby programs. No npm, Rust toolchain, Kiln checkout or
Cultiv installation is needed. The demo and the Claude app work with no
config file. The optional settings file is ~/.config/rustycanvas/config.yml.

## Preview limits

* This is an ad hoc signed developer build. It has no Apple notarization.
  If macOS blocks it, report the exact message to the maintainer.
* Use synthetic or non-sensitive examples. The app keeps local plaintext
  journals under ~/Library/Application Support/RustyCanvas. Existing
  workspaces keep their legacy RustyRuby Claude directory. Claude uses
  its normal tools and account. The canvas runs generated Ruby in an
  isolated worker and filters its output. This experimental sandbox has
  no hard memory limit.
* Only new Claude sessions have the updated decision tool schema. The app
  cannot infer all decisions and does not treat a panel update as consent.
* This kit pins preview gem versions. Use a separate Ruby environment
  if another project already uses StreamWeaver.
