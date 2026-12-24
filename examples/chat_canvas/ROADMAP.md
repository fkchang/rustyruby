# Red Leader follow-up decisions

Red Leader, formerly RustyCanvas, takes its name from the person
directing a squadron of agents. Red nods to Ruby. Both command names
open the same sessions and History.

[Ruby to RustyRuby progress](PROGRESS.md) tracks the current runtime split,
measurements and next experiments. Update it when a port lands or a trial
changes what we intend to keep in Ruby.

## Fleet experiment

The [map and board](hosted/README.md#fleet) share one roster. The first
map uses responsive rows of illustrated planets. Test whether stable
spatial positions would make familiar projects faster to find. Keep
the artwork independent of the data source and host-specific actions.

## Session lifecycle experiment

The recurring problem is recognizing prior work at the moment it becomes
useful again. Earlier triage tools supported rich manual labels, priority
and intent. Maintaining them and revisiting a growing backlog became
another job. Test whether fewer live sessions and a useful handoff at
exit reduce that burden.

The [first pass](hosted/README.md#close-find-and-resume) uses Herdr process
liveness independently of any agent exit hook. The existing local layout
holds one history entry per closed conversation. The journal supplies the
review. When naming a new tab or workspace, offer at most one relevant
closed conversation alongside live matches. Opening the suggestion only
reviews it. No periodic inbox or tagging step.

Try the following with a real completed task. Close it, relaunch, search by a
fragment of the goal, and decide from the preview whether to resume. Later
try starting related work without remembering the old session name. Record
misses, distracting suggestions and duplicate launches before adding more.

If retrieval still fails, test an optional local provider for richer
handoffs or resurfacing work when a dependency changes. Let a scrum master
consume the same record by conversation ID. Keep task completion, external
updates and any inference about abandonment separate from process exit.
Defer snooze, close-when-idle, automatic pruning and bulk triage until
a specific failure warrants them.

## Distribution

1. **Contributor preview.** Contributors pull RustyRuby main and build locally. Use the [source workflow](CONTRIBUTING.md). Start with Claude
   Code and a project he already uses. Watch how he discovers the two panels,
   reviews old decisions and returns to a session after a viewer restart.
2. **Team trial.** After a week or two of feedback, try another developer's
   Mac without Rust. Check the installer prompts, empty caches, clean shell
   startup, no Cultiv, and that project Ruby versions survive. Record time to
   first useful canvas, setup failures and any confusing permissions.
3. **Gem distribution.** Release SlimGraphR before StreamWeaver, then use the
   released versions in Red Leader. Keep the two commands
   `gem install redleader` and `redleader install`. Only the second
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
Candidates are ⌘B and ⌘⌥B for sidebars, and ⌘⇧Return to expand or restore the
focused panel. Escape already restores an expanded panel. The hosted window uses
⌘N for a workspace, ⌘T for a tab, ⌘E to edit it, ⌘, for Settings, ⌃Tab and
⌃⇧Tab to move between tabs, ⌘W for tab close, ⌘⇧W for detach and ⌘⇧T for review.

For splits, consider an optional Emacs-style prefix inspired by
[Herdr's configurable prefix](https://herdr.dev/tui/docs/config-reference/).
Try C-x o for focus, C-x 1 for maximize, C-x 2 and C-x 3 for splits,
and C-x 0 to hide the pane. Terminal applications must retain Ctrl-X by
default. Hiding a pane should never terminate a session.
