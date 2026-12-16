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
Alt-1 through Alt-4 (Option on macOS) cycles Name, Role, Department, or Hours through
descending, ascending, and ID order. Hours sort numerically.

**Search crew** filters by Name, Role, and Department. The open form groups
Name and Role under **Identity**, and Department and Hours under
**Assignment**. The shared resource's screen controls the display order
independently of the schema and CSV.

**Shift report** shows the saved member count, total hours, and overtime
hours for the records matching the search and the selected **All**,
**Overtime**, or **Regular** filter. **Group by Department** adds department
subtotals below the filtered total. Saving or deleting a record refreshes
the report.

Use Up and Down to select a row. Press Enter, double-click the row, or
choose **Open selected** to edit the crew member. Save stores changes and
Revert reloads the last saved values. Closing the editor returns focus to
the selected row if it still matches the search. Closing a dirty editor
offers Save, Discard, or Cancel.

Choose **New crew member** to add a record, including when the roster is
empty. To delete a saved record, open it and choose **Delete record**. The
confirmation shows its saved name and ID. Save or revert any draft before
deleting. If another interface changes the record after you opened it,
refresh the list and reopen it before attempting a write again.

The open editor shows read-only **Overtime hours** and **Overtime** from the
saved Hours. **Overtime shift** is highlighted when the saved record has
overtime. Hours above 40 require a department other than `Unassigned`.
The same rule checks CSV imports. An invalid edit stays in the form and
the Department field explains what to change. The generated
`roster_computed` component contains the compiled rules from the shared
resource. Keep it alongside `app.rb` when copying the example.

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

[The shared roster resource](../crew_roster/resource.rb) defines the model,
ordered fields, actions, and sample rows. The generated [schema](schema.rb),
[CSV](sample_crew.csv), and [launcher](app.rb) run together as a standalone
GPUI example. `CrewMember` uses `crew_members` with integer `id`, required
text `name`, `role`, and `department`, and nonnegative integer `hours`.
Keep IDs stable across edits. After editing the resource, regenerate and
check the portable examples from the repository root with Ruby 3.4 or newer.

```sh
ruby examples/crew_roster/sync.rb
ruby examples/crew_roster/sync.rb --check
```

The sync commands update example source files. To use an existing database
from before Department was added, apply the upgrade in the
[shared roster instructions](../crew_roster) first. An upgraded table can
keep `department` as its last physical column. The GPUI app reads and writes
fields by name and opens the supplied database without migrating or seeding it.
