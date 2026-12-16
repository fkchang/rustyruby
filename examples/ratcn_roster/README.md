# Crew Roster

The roster is a native Ratcn terminal app with an editable crew table. It
starts with Ada, Grace, and Matz. When launched without arguments, edits
last for the session. The app uses Ruby and Cargo locks and a local path
gem for the roster database binding.

Use Ruby 3.4+, Bundler, and a Rust toolchain compatible with Ratcn 0.1.1.
Install the local gems using the [Ratcn Review instructions](../ratcn_review)
and build and install `rustyruby-seaorm` from `packages/rustyruby-seaorm`.
Keep the entire example directory when copying it to another location.
From that directory, run the roster.

```sh
bundle install
bundle exec rustyrb run app.rb
```

## Shared SQLite database

Pass the absolute path to an existing Crew Roster database.

```sh
bundle exec rustyrb run app.rb -- --database "/tmp/shared crew.sqlite"
```

To create and seed a **new** database, pass both flags. Use a path in an
existing directory.

```sh
bundle exec rustyrb run app.rb -- --database "/tmp/shared crew.sqlite" --init-db
```

Only explicit initialization seeds a database. It requires an unused
filename. Opening an existing roster preserves its records, including an
empty crew table. Use the same absolute path with the
[GPUI Crew Roster](../gpui_roster).

Ratcn checks the saved record's ID and original field values before
writing. If the record changed since you opened the roster, the edit
stays in the form. Revert returns to the last values this session loaded.
Reopen the roster to load a newer database snapshot.

The [three-interface setup](../gpui_roster/README.md#one-crew-roster-in-three-interfaces)
shows how to use the same absolute database path with the desktop and web
rosters. The [canonical model](../gpui_roster/schema.rb) supplies the schema,
the generated Ruby row type in `crew_member.rb`, and the field order.
The seed rows come from the [canonical CSV](../gpui_roster/sample_crew.csv).
The generated files travel with this example. From the repository root,
run `ruby examples/gpui_roster/sync_ratcn.rb --check` to detect drift.

## Editing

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
