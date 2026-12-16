# Crew Roster

Crew Roster uses GPUI Kit's DataTable for sorting and selecting saved crew
members. Install `rustyruby`, `rustyruby-seaorm`, and `rustyruby-gpui` from the
same checkout and use Ruby 3.4 or newer. Run from this directory.

```sh
bundle install --local
bundle exec rustyrb app.rb
```

On the first run, choose **Import crew members CSV**, select
`sample_crew.csv`, and confirm the review. The file adds Ada, Grace, and Matz,
in that order, to a fresh database. Importing the file again adds another
set of records.

Click a table header's sort button to sort by that column. With table focus,
Alt-1 through Alt-3 (Option on macOS) cycles Name, Role, or Hours through
descending, ascending, and ID order. Hours sort numerically.

Use Up and Down to select a row. Press Enter, double-click the row, or
choose **Open selected** to edit the crew member. Save stores changes and
Revert reloads the last saved values. Closing the editor returns focus to
the selected row if it still matches the search. Closing a dirty editor
offers Save, Discard, or Cancel.

## One crew roster in three interfaces

The desktop app, [Ratcn terminal app](../ratcn_roster), and
[Topcoat web starter](../../packages/rustyruby-topcoat/README.md#crew-roster)
can use one SQLite file with the same `CrewMember` model.
Use a fresh absolute path for a trial. From the repository root, after
installing the local gems and running Bundler in each native example, run
these commands in one shell.

```sh
DB="$(mktemp -d)/crew.sqlite"
(cd examples/ratcn_roster && bundle exec rustyrb run app.rb -- --database "$DB" --init-db)
(cd examples/ratcn_roster && bundle exec rustyrb run app.rb -- --database "$DB")
(cd examples/gpui_roster && bundle exec rustyrb run app.rb -- --database "$DB")
```

Quit each app before the next command, or export the same absolute
`DB` value in separate shells. Initialization creates and seeds the file
once. Skip initialization for an existing roster. Skip the desktop CSV
import when the file already contains the sample crew.

For the third interface, use the current Topcoat gem to generate a fresh
starter in a temporary directory. Run this in the same shell so `DB`
still points to the native roster.

```sh
WEB="$(mktemp -d)/crew"
rustyrb-topcoat new "$WEB" --example roster
(cd "$WEB" && rustyrb-topcoat run app.rb --database "$DB")
```

Shared mode skips migrations and seeds. Without `--database`, the web
starter uses its own database. Reload the page to see native edits.

To check the connection, change Grace's hours in one interface, save,
and reopen the same database in another. Ratcn reads at launch. In GPUI,
close any saved editor and refresh the list before reopening the record.
An unsaved draft stays local to its editor.

## Maintaining the model

[Schema](schema.rb) and [seed rows](sample_crew.csv) here are canonical.
`CrewMember` uses the SQLite table `crew_members` with an integer primary
key `id`, required text `name` and `role`, and integer `hours`. Keep
IDs stable across edits. To regenerate Ratcn's portable schema, CSV and
Ruby row type after editing the canonical files, run these from the repo
root with Ruby 3.4+ and the local SeaORM integration available.

```sh
ruby examples/gpui_roster/sync_ratcn.rb
ruby examples/gpui_roster/sync_ratcn.rb --check
```

To refresh the portable Topcoat model and verify both copies, run these
from the repository root.

```sh
ruby packages/rustyruby-topcoat/script/roster_contract.rb --write
ruby packages/rustyruby-topcoat/script/roster_contract.rb
ruby examples/gpui_roster/sync_ratcn.rb --check
```

The sync commands update example source files only. Existing databases
need a separate migration if the schema changes.
