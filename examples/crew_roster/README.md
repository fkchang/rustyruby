# One Crew Roster, three interfaces

[resource.rb](resource.rb) defines the fields, constraints, table name and
sample records for the [GPUI desktop](../gpui_roster), [Ratcn terminal](../ratcn_roster)
and [Topcoat web](../../packages/rustyruby-topcoat/README.md#crew-roster) examples.

```ruby
field :name, :string
field :role, :string
field :department, :string
field :hours, :integer, min: 0
```

The checkout runs this declaration with Ruby to generate portable source
files. Each UI keeps its own controls and storage adapter. Users of a
generated example can build it outside the monorepo.

## Arrange the screen

The resource declares the layout once for all three interfaces.

```ruby
screen :crew, title: "Crew Roster" do
  search label: "Search crew"
  table :name, :role, :department, :hours
  section "Identity", :name, :role
  section "Assignment", :department, :hours
  summary
  report "Shift report", filter: :overtime, group_by: :department, metrics: %i[count hours overtime_hours]
end
```

Move Assignment above Identity and regenerate to put the shift information
first in all three forms. The order of the form sections is independent of
the table columns, SQLite parameters and import CSV. The terminal, desktop
and web adapters choose how to lay out controls for the space available.

- `search` uses all searchable fields by default. Pass field names before
  `label:` to narrow the search.
- `table` puts the named columns first, followed by any other sortable
  fields. The web roster uses this order for its sort controls.
- Each stored field can appear in one section. Unplaced fields get an
  **Other** section, so a newly added field appears immediately.
- `summary` orders the computed fields. Without arguments it follows
  declaration order.

Run `ruby examples/crew_roster/sync.rb` and rebuild the examples after
editing the layout. Use `--check` to detect stale generated files.

## Filter and report on shifts

Choose **All**, **Overtime** or **Regular** and apply a search. The list
and report use the same matching saved records. **Group by Department**
adds subtotals in department order. For example, set Grace to 45 hours and
add Nora in Operations with 42 hours. With the other two original members,
All shows 4 members, 106 hours and 7 overtime hours. Operations alone
accounts for 2 members, 87 hours and all 7 overtime hours.

The [report definition](report.rb) generates shared Rust helpers that
reuse the existing overtime rules. Totals use 128-bit integers. No matching
records gives zero totals. No report rows are stored in SQLite. To report
by role, change `group_by: :department` to `group_by: :role` in the resource,
regenerate and rebuild. Remove the report declaration to omit its controls.

## Share actions

The same resource declares which actions the three apps offer.

```ruby
actions :create, :read, :update, :delete, confirm: [:delete]
```

Create a member, save, then refresh or reopen the roster in another app.
SQLite assigns the ID. Editing a member keeps that ID, even after sorting
or filtering changes the row order. Deletion requires confirmation. Cancel
leaves the row intact. Use a disposable roster to try deleting the last
member and creating a new one from the empty list.

To allow edits but prevent creation and deletion, change the declaration
to `actions :read, :update` and regenerate. That is also the default when
the declaration is omitted. The action list controls the generated apps.
Anyone with direct write access to the database can still modify it.

The [action definitions](actions.rb) generate parameterized SQLite
statements from stored fields. The original values and ID identify the
record for updates and deletes, so a stale draft cannot silently replace a
newer edit. The adapters handle forms, prompts and refreshing their views.

## Share computed fields

[The resource](resource.rb) also defines read-only values. The first rule
measures overtime hours and the second calls it to determine eligibility.

```ruby
computed :overtime_hours, :integer, label: "Overtime hours" do |hours|
  extra = hours - 40
  extra.positive? ? extra : 0
end

computed :overtime, :boolean, label: "Overtime" do |hours|
  overtime_hours(hours).positive?
end
```

Try saving 39, 40 and 45 hours. Expect zero, zero and five hours of
overtime. The flag becomes true only on the last save. Ratcn shows both
values in the table, GPUI in the selected record's details and Topcoat
beside the record. Refresh or reopen to see another app’s saved changes.

The generator reads each block as Ruby source. Ratcn compiles those Ruby
helpers with the app. The desktop and web generators embed the Rust
functions emitted by the same compiler. These computed fields take named
integer columns and return an Integer or Boolean. They stay out of SQLite,
the import CSV and editable form fields.

To change the threshold, edit `hours - 40` once in the resource, regenerate
as shown below and rebuild the apps. No database migration is needed.
Use `ruby spec/verify_crew_resource.rb` to check the three generators and
test a different threshold in a temporary checkout.

## Show warnings and validate edits

The resource uses the same overtime calculation for display and validation.

```ruby
highlight :overtime, label: "Overtime shift", tone: :warning

invalid_if :unassigned_overtime, field: :department, message: "Choose a department for overtime." do |hours, department|
  overtime(hours) && department.strip.downcase == "unassigned"
end
```

A saved record above 40 hours gets an **Overtime shift** warning. New and
updated records can use **Unassigned** through 40 hours. At 41 hours or
more, choose a department before saving. Whitespace and case do not bypass
the check. A rejected save leaves the draft available for correction.

`highlight` refers to a computed Boolean. `invalid_if` returns a Boolean
and can use stored String and Integer columns. Its `field` identifies where
to show the message. These rules travel with the generated applications.
Run the sync command below and rebuild after editing them. They do not
add columns or constrain writes made by independent SQLite clients.

## Change a field

Edit the declaration and its seed rows together in `resource.rb`. For example,
add `field :station, :string` and supply `station:` for each crew member.
From the repository root with Ruby 3.4 or newer, run

```sh
ruby examples/crew_roster/sync.rb
ruby examples/crew_roster/sync.rb --check
```

The first command regenerates all three examples. The second reports
drift without writing files. Review the diff before committing. Regeneration
leaves SQLite files and previously installed copies alone. Rebuild the
Topcoat gem and generate a fresh starter to pick up web changes.

## Try all three on one file

Follow the installation instructions linked above for each UI. After
installing the local gems and running Bundler in both native examples,
use one shell from the repository root. Exit each native app to continue.

```sh
DB="$(mktemp -d)/crew.sqlite"
(cd examples/ratcn_roster && bundle exec rustyrb run app.rb -- --database "$DB" --init-db)
(cd examples/gpui_roster && bundle exec rustyrb run app.rb -- --database "$DB")
WEB="$(mktemp -d)/crew"
rustyrb-topcoat new "$WEB" --example roster
(cd "$WEB" && rustyrb-topcoat run app.rb --database "$DB")
```

Initialization seeds the roster once. Skip the desktop CSV import when the
sample records are already there. Edit Grace’s department, save, then refresh
or reopen another interface using the same `DB` path. To reopen Ratcn, omit
`--init-db`. An unsaved draft stays in its original editor.

## Upgrade the previous SQLite example

Close the apps and back up the original file first. For the previous
four-column native schema, run this once with the SQLite CLI installed.

```sh
ruby examples/crew_roster/upgrade.rb "$DB"
```

The command checks the existing table and adds a required Department column
inside a transaction. Existing members start in **Unassigned**, including
those with names matching the sample rows. An empty roster stays empty.
The command refuses a missing file, a different schema or a second upgrade.
Future changes to stored fields need their own migration.
