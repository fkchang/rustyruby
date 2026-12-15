# Ratcn Review

A standalone RustyRuby terminal app. It mounts a checkbox and button, then
shows two independently searchable review lists. Both lists use scoped
action IDs. Choosing **Release shared** asks for confirmation before removing it from the release choices.
**Release reserve** stays visible when it matches the search and is disabled.

Use Ruby 3.4+, Bundler, and a Rust toolchain that supports Ratcn 0.1.1.
Build the unpublished Ruby gems from the repository root.

```sh
artifacts="$(mktemp -d)"
gem build rustyruby.gemspec --output "$artifacts/rustyruby-0.0.1.gem"
(cd packages/rustyruby-ratcn && gem build rustyruby-ratcn.gemspec --output "$artifacts/rustyruby-ratcn-0.1.0.gem")
gem install "$artifacts/rustyruby-0.0.1.gem" "$artifacts/rustyruby-ratcn-0.1.0.gem"
```

Copy this example directory wherever you want to run the app. In that
directory, Bundler resolves the gems and RustyRuby resolves
`require 'rustyruby/ratcn'`. The example includes Ruby and Cargo lockfiles.

```sh
bundle install
bundle exec rustyrb run app.rb
```

Press Space to toggle **Approved**. Tab to **Review approval** and press Enter
to open its confirmation. Tab to **Confirm** and press Enter to review. Escape
or **Cancel** dismisses it and returns focus to **Review approval**.

Tab again to search Build choices. Tab into a results list, use the arrow keys
to move its cursor, then press Enter to choose. **Release shared** also opens a
dialog with **Cancel** focused. Confirm to remove that row. Escape clears a
focused search when the panel has no open dialog. Ctrl-C quits from either.

Try the app in a terminal about seven rows tall. Page Down from **Approved**
to read the guide at the end. Pressing Space once brings the checkbox back
into view. Shift-Tab from the checkbox wraps to the offscreen Release list.
Press Down then Enter to open its confirmation in the visible window.

The Build list has more choices than fit on a short screen. Use Down to reach
**Build nightly** and resize the terminal while that row is focused.

You can also click **Approved**, **Review approval**, either search input,
or a visible result. Click **Cancel** or **Confirm** in a dialog. Try Page
Down in a short terminal and click an exposed Build result to review that
specific row.


## Draft form

```sh
bundle exec rustyrb run form.rb
```

Type a name and an optional review note. Enter in either field and the
**Submit** button run the same local validation. A blank name leaves the
draft in place. A valid submission displays the two values in the terminal.
**Clear draft** asks before resetting both fields. Escape keeps the draft
and returns focus to **Clear draft**. Tab, Shift-Tab, and mouse clicks
move between the fields and buttons.


## Multiline note

```sh
bundle exec rustyrb run multiline.rb
```

Type notes across several lines and use Tab to reach **Submit note**.
The demo displays an escaped preview so you can see the exact line breaks.
Whitespace alone leaves the draft in place. **Clear note** asks before
discarding the text. Escape keeps the draft and caret, even after a resize.
