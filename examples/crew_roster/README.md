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
