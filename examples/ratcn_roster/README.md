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
rosters. The [shared Crew Roster resource](../crew_roster/resource.rb) supplies the
screen layout, schema, and seed rows. The generated Ruby row type lives
in `crew_member.rb`.
The generated files travel with this example. From the repository root,
run `ruby examples/gpui_roster/sync_ratcn.rb --check` to detect drift.

## Editing

Up and Down move the table cursor. Enter loads that member's Name, Role,
Department, and Hours into the form. Moving the cursor leaves the active
editor on the accepted member. To switch away from an edited draft, Save or Revert first.

Left and Right choose a column. Press lowercase `s` to sort the active
column. Alt-1 through Alt-4 also sort Name, Role, Department, and Hours when
the terminal sends those chords. The first sort is ascending and repeating it
reverses the order. Hours compare as integers. Saving Hours can reorder
a row while keeping its member ID selected and its editor open.

Choose **New member** to begin a draft, or enter fields first and then choose
**New member**. Save assigns the new member an ID. To remove a saved member,
choose **Delete member** and review the name and ID shown in the confirmation.
Cancel keeps the row. An external change blocks deletion until you reopen
with the current record.

The table shows Name, Role, Department, and Hours. The form groups fields
under Identity and Assignment. The selected member’s Saved details show
Overtime hours and Overtime from the saved Hours. They refresh after a
successful save or after reopening and selecting the member.

For a selected member, **Warning: Overtime shift** reflects their saved
hours. Enter a department other than Unassigned before saving overtime.
A rejected save keeps the draft and the warning for the last saved record.

Tab to Search crew, type part of a name, role, or department, and press Enter.
Tab through the edit fields and press Enter on Save or Revert. Name, Role,
and Department are required. Hours accepts canonical nonnegative decimal
integers such as 0, 7, or 12. In a small terminal, Tab follows the form
controls and Page Up and Page Down scroll the panel. Ctrl-C exits.

## Shift report

Tab past **Delete member** to reach the report controls. In a short terminal,
press Page Down from those controls to read the totals. Select **All**,
**Overtime**, or **Regular** to filter the table and report together. The
filter combines with the applied **Search crew** query. **Group by Department**
adds alphabetically ordered department subtotals beneath the overall total.
The report uses saved records and refreshes after a successful create, save,
or delete. A filter with no matching records shows zero totals.
