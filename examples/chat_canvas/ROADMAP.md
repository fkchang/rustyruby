# RustyCanvas follow-up decisions

[Ruby to RustyRuby progress](PROGRESS.md) tracks the current runtime split,
measurements and next experiments. Update it when a port lands or a trial
changes what we intend to keep in Ruby.

## Distribution

1. **Contributor preview.** Contributors pull RustyRuby main and build locally. Use the [source workflow](CONTRIBUTING.md). Start with Claude
   Code and a project he already uses. Watch how he discovers the two panels,
   reviews old decisions and returns to a session after a viewer restart.
2. **Team trial.** After a week or two of feedback, try another developer's
   Mac without Rust. Check the installer prompts, empty caches, clean shell
   startup, no Cultiv, and that project Ruby versions survive. Record time to
   first useful canvas, setup failures and any confusing permissions.
3. **Gem distribution.** Release SlimGraphR before StreamWeaver, then use the
   released versions in RustyCanvas. Keep the two commands
   `gem install rustycanvas` and `rustycanvas install`. Only the second
   command should offer optional host tools. Ship native programs and assets
   in platform gems. Keep upgrades and account login explicit. Test the
   release artifacts from RubyGems before removing the temporary Git builds.

## Terminal rendering experiment

The [existing benchmark](scale/README.md) measured simulated sessions, with
three mounted panes. At 5 and 80 sessions the idle viewer footprint was
about 224 MiB in both runs. It did not measure sustained terminal output.

Compare the existing Herdr → Ruby → HTTP/base64 → xterm.js path with Herdr
→ Rust → alacritty_terminal → GPUI. Keep the same PTYs, pane limit, input
and StreamWeaver workload. Measure key-to-paint latency, output throughput,
scrollback responsiveness, tab switching, CPU and memory at 5, 20 and 80
sessions. Check IME, selection, clipboard, Unicode, Option-as-Meta, Shift-Return
and resize. The [Alacritty crate](https://docs.rs/alacritty_terminal/latest/alacritty_terminal/)
supplies terminal state. We would own drawing and input. Reuse a compatible
GPUI implementation if possible. Keep xterm.js until measurements justify
the work. Express the view and actions in RustyRuby where practical.

## Keyboard design to try later

Preserve ⌘K for fuzzy navigation. Try a leading > for actions. Compare
discoverability and focus behavior with Herdr, T3 and Rex before finalizing.
Candidates are ⌘T for a tab, ⌘N for a workspace, ⌘B and ⌘⌥B for sidebars,
and ⌘⇧Return to expand or restore the focused panel. Escape already restores
an expanded panel. Keep the Mac window commands for minimize and close.

For splits, consider an optional Emacs-style prefix inspired by
[Herdr's configurable prefix](https://herdr.dev/tui/docs/config-reference/).
Try C-x o for focus, C-x 1 for maximize, C-x 2 and C-x 3 for splits,
and C-x 0 to hide the pane. Terminal applications must retain Ctrl-X by
default. Hiding a pane should never terminate a session.
