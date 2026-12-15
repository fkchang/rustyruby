# Crew Roster

The roster is a native Ratcn terminal app with an editable crew table. It
starts with Ada, Grace, and Matz and keeps changes for the current session.
The app uses `require 'rustyruby/ratcn'` and includes Ruby and Cargo locks.

Use Ruby 3.4+, Bundler, and a Rust toolchain compatible with Ratcn 0.1.1.
Install the local gems using the [Ratcn Review instructions](../ratcn_review).
From this directory, run the roster.

```sh
bundle install
bundle exec rustyrb run app.rb
```

Up and Down move the table cursor. Enter loads that member's Name, Role,
and Hours into the form. Moving the cursor leaves the active editor on the
accepted member. To switch away from an edited draft, Save or Revert first.

Left and Right choose a column. Press lowercase `s` to sort the active
column. Alt-1, Alt-2, and Alt-3 also sort Name, Role, and Hours when the
terminal sends those chords. The first sort is ascending and repeating it
reverses the order. Hours compare as integers. Saving Hours can reorder
a row while keeping its member ID selected and its editor open.

Tab through the fields and press Enter on Save or Revert. Name and Role
are required. Hours accepts canonical nonnegative decimal integers such as 0, 7, or 12. Ctrl-C exits.
