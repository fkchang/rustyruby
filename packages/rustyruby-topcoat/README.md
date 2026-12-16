# rustyruby-topcoat

Compile Ruby files into native Topcoat servers with Toasty and SQLite.
The [task board](examples/app.rb), [library](examples/library.rb) and
[crew roster](examples/roster.rb) use
the same compiler. Topcoat renders the HTML on the server and translates
reactive expressions into browser code.

## Install

Use Ruby 3.4 or newer with the RustyRuby core gem, Rust 1.99 or newer,
Cargo and a native C build toolchain including CMake. The gem includes
a Cargo lockfile, UI source, templates and examples. The first build
downloads crates unless they are already cached.

From a RustyRuby checkout, build the local gems with the same Ruby.

```sh
gem build rustyruby.gemspec
gem install --no-document ./rustyruby-0.0.1.gem
cd packages/rustyruby-topcoat
gem build rustyruby-topcoat.gemspec
gem install --no-document ./rustyruby-topcoat-0.1.0.gem
```

Skip the first two commands if RustyRuby 0.0.1 is already installed.
If the default Rust is older, select an installed toolchain with
`export RUSTUP_TOOLCHAIN=1.100.1`.

## Create an app anywhere

```sh
rustyrb-topcoat new my-board
cd my-board
rustyrb-topcoat test
rustyrb-topcoat run
```

Open http://127.0.0.1:3000. Edit `app.rb` and `style.css`, then restart to
rebuild. The generator only writes to a new directory. To try the library
starter, use a second shell.

```sh
rustyrb-topcoat new reading-list --example library
cd reading-list
PORT=38727 rustyrb-topcoat run
```

Open http://127.0.0.1:38727. Add a Le Guin title, then mark it read. It
leaves the unread list and stays in the author's catalog. Choose **Edit**
beside any catalog title to rename it, even after marking it read.

## Render a shared resource

The [Project Manager declaration](../../examples/project_manager/resource.rb)
and [Crew Roster declaration](../../examples/crew_roster/resource.rb) use
the same Topcoat renderer. It takes one resource and returns portable file
contents. The renderer needs only `script/roster_contract.rb` and its two
adjacent templates, `roster.rb.erb` and `roster_test.rs.erb`. Requiring it
does not load a checkout or either example.

From the repository root with Ruby 3.4+, generate a standalone Project
Manager directory and run the installed Topcoat command.

```sh
ruby -r./examples/project_manager/resource -r./packages/rustyruby-topcoat/script/roster_contract -e '
  files = RosterContract.files(ProjectManager::RESOURCE)
  Dir.mkdir("my-projects")
  files.each { |name, content| File.binwrite(File.join("my-projects", name), content) }
'
cd my-projects
rustyrb-topcoat test
rustyrb-topcoat run app.rb
```

The generated files are `app.rb`, `app_test.rs`, and, only for resources
that need compiled helpers, `app_computed.rs`. Topcoat supplies the default
stylesheet and runtime. This single-resource interface currently accepts
searchable text fields and required nonnegative integers. Project and
assignee are text in this first Task screen.

For a database already initialized by a native interface, run
`rustyrb-topcoat run app.rb --database "/absolute/path/to/tasks.sqlite"`.
The adapter checks the declared table and columns without migrating or
seeding them. Project Manager expects the five Task fields plus ID. The
simpler task board starter has a different schema and uses a separate
database.

The [browser check](test/project_manager_browser.cjs) takes the URL of
a disposable Project Manager seeded from the shared declaration. It tests
numeric priority order, search, validation, create, edit, reload, delete
confirmation and cancel at a 360-pixel viewport.

## Crew Roster

```sh
rustyrb-topcoat new crew --example roster
cd crew
rustyrb-topcoat test
PORT=38748 rustyrb-topcoat run
```

Open http://127.0.0.1:38748 and choose **Hours ascending** to see Grace
(2), Matz (7) and Ada (12). These are the same seed records as the RatCN
and GPUI rosters. The web app uses its own SQLite file. Search matches
name, role or department, ignoring case. Cancel discards edits. Save validates
all fields before writing the selected row by ID.

```ruby
procedure :save_member, id: Integer, name: String, role: String, department: String, hours: String do
  CrewMember.find(id).update(name:, role:, department:, hours:)
end
```

The form sends text so the server can report bad input without losing
the draft. Name, role and department must contain non-whitespace characters. The
`:nonnegative_integer` field stores hours as a signed 64-bit integer.
After trimming whitespace, it accepts 0 through 9223372036854775807 in
decimal form without signs, fractions or leading zeros. Editing text updates the matching search columns in the same write.

### Arrange the roster screen

The checkout [resource](../../examples/crew_roster/resource.rb) controls the
heading, search label and searchable fields, row columns and sort options,
form sections, and order of computed details. The web starter generates
native HTML fieldsets for both New member and Edit. On narrow screens they
stack vertically.

```ruby
screen :crew, title: "Crew Roster" do
  search label: "Search crew"
  table :name, :role, :department, :hours
  section "Identity", :name, :role
  section "Assignment", :department, :hours
  summary
end
```

Reordering sections changes the form without changing the table. Moving
table columns changes the list and sort menu without changing the form.
Input names bind to the procedure's original field order, including the
values checked for stale edits. Search scope is independent of the
stored search columns. These layout changes require no database migration.

Run `ruby script/roster_contract.rb --write` from the package directory to
refresh the starter after changing the shared resource. To exercise the
[alternate layout](test/alternate_screen.rb), generate a roster starter and
replace only its disposable copy of `app.rb` with the output of
`ruby test/alternate_screen.rb`. Launch that copy on a disposable SQLite
file and pass its URL to `node test/screen_browser.cjs` from this directory.
The check creates, edits and deletes a test member at a 360-pixel viewport.

### Shift report

Use **All**, **Overtime** or **Regular** to filter the search results.
**Group by Department** adds alphabetical subtotals below the overall
total. The same rows feed both the report and the editable list. The
totals change on each search, filter change or successful write. An
empty result shows zero totals. Sorting changes only the list order.

The shared screen uses this declaration.

```ruby
report "Shift report", filter: :overtime, group_by: :department, metrics: %i[count hours overtime_hours]
```

The portable helper module includes the shared filter and report functions.
They use the existing overtime computations and 128-bit totals. No report
data is stored. The web adapter filters the searched rows in server memory
and requires an unpaged query so every matching row contributes. A screen
without a report keeps its existing controls.

### Crew actions

Choose **New member** even when the roster is empty. Fill in the four
stored fields and select **Add member**. The form preserves invalid drafts
and calculates overtime after saving. Search and sort stay active. Clear
the search if the new member falls outside the current results.

**Delete** opens a review with the saved name and ID. **Cancel** makes no
write. **Confirm delete** removes that ID only if the stored values still
match the reviewed row. A stale edit or deletion reports a conflict.
Reload before retrying. This demo has no accounts or authorization.

The checkout generator reads the [shared action policy](../../examples/crew_roster/resource.rb)
and embeds its parameterized write statements in the portable source.
Read queries use Toasty for filtering and ordering. The standalone app
also writes its lowercase search columns atomically. The shared adapter
uses the native statements without adding columns. A resource declaring
only read and update emits neither create nor delete controls or procedures.
The generator requires confirmation for delete.

### Read-only overtime values

Each row displays **Overtime hours** and **Overtime** from the saved hours.
For example, saving 40 shows 0 and false. Saving 47 shows 7 and true.
A refresh also picks up changes saved by another interface. Drafts leave
these values alone until Save succeeds.

The [shared resource](../../examples/crew_roster/resource.rb) supplies both
Ruby calculations. The checkout generator copies their compiled functions
in declaration order into [roster_computed.rs](examples/roster_computed.rs).
The Ruby starter renders the results inside a keyed row.

```ruby
computed_value :overtime_hours, :integer, "Overtime hours", member.hours
computed_value :overtime, :boolean, "Overtime", member.hours, warning: "Overtime shift"
```

The generated starter includes `app_computed.rs`. Keep it beside `app.rb`.
If you rename the app, use the same stem for the `_computed.rs` file.
Computed values take stored 64-bit integers and return integers or booleans.
They add no form inputs, database columns, migrations or sorting options.

### Conditional presentation and validation

**Overtime shift** appears only on saved rows whose overtime flag is true.
The badge reflects the last successful save while you edit a draft.

Try entering 41 hours and `Unassigned` in Department. On create or edit,
the server returns “Choose a department for overtime.” Department is marked
invalid and the draft stays open. Choosing a department or reducing the
hours to 40 lets you save. Case and surrounding whitespace are ignored.

The generator copies the resource's compiled validation functions after
the computed helpers in the same module. Both the standalone and shared
roster call those functions on parsed fields before writing to SQLite.
The UI uses the returned message and the rule's field metadata. To check
the stored rows during rejected browser submissions, set `ROSTER_SQLITE`
to the absolute path of the disposable database used by the test server.

### Open the native Crew Roster database

To edit the same records as RatCN and GPUI, pass the absolute path of an
existing native database to the installed launcher from your roster directory.

```sh
rustyrb-topcoat run app.rb --database "/absolute/path/to/shared crew.sqlite"
```

This option takes precedence over `TOPCOAT_DB`. It selects the five-column
`crew_members(id INTEGER PRIMARY KEY, name TEXT, role TEXT, department TEXT, hours INTEGER)`
adapter at compile time. It accepts signed 64-bit IDs, skips both migrations
and seeds, and leaves an empty table empty. Create the database with the
native roster's initializer first. Without the flag, the starter continues
to manage its own SQLite file and search columns.

In shared mode search uses SQLite LIKE on the original text fields, with
ASCII case folding. Sorting uses the stored columns. Reload to see changes
from another application. A save checks the original values as well as
the ID. If the row has changed or disappeared, the draft stays visible.
Copy any wanted changes before reloading.

The checkout's [shared resource](../../examples/crew_roster/resource.rb)
defines the fields, constraints and records for all three interfaces.
From the repository root, run `ruby examples/crew_roster/sync.rb` to
regenerate all three. The Topcoat-only entry point is
`ruby packages/rustyruby-topcoat/script/roster_contract.rb --write`.
Omit `--write` to check the complete Ruby starter, compiled helpers and native tests.
Rebuild and reinstall the gem to generate a new standalone copy. The
installed starter works without the checkout.

Column order is irrelevant. The shared adapter checks names, SQLite
types and the primary key. It binds each edited field and checks every
original value in one update. The old four-column native database requires
the [explicit upgrade](../../examples/crew_roster/README.md#upgrade-the-previous-sqlite-example).
Keep the original file backed up. Topcoat never upgrades the shared file
on startup. An older standalone Topcoat database has its own migration
history and search columns. Use a fresh standalone directory for the new
starter, or point it at a compatible native database with `--database`.

The checkout integration test uses temporary databases for the fresh and
upgraded layouts, with two Chrome sessions for conflicting edits. Run
`ruby /path/to/packages/rustyruby-topcoat/test/verify_shared_roster.rb`
from a freshly generated roster directory with the installed command,
sqlite3, Node, Chrome and playwright-core available.

## Commands and Ruby API

| Command | Result |
| --- | --- |
| `rustyrb-topcoat emit [FILE.rb]` | Print generated main.rs without running Cargo. |
| `rustyrb-topcoat build [FILE.rb]` | Build the debug executable and print its path. |
| `rustyrb-topcoat run [FILE.rb]` | Build and start the server. |
| `rustyrb-topcoat test [FILE.rb]` | Run the matching native tests from FILE_test.rs. |

All four commands default to `app.rb`. Use `rustyrb-topcoat` directly.
The gem supplies its own launcher and requires no changes to the core CLI.
Native builds live under `.rustyruby/topcoat/build/<file stem>` beside the
Ruby file. Keep that directory and the Cargo source cache for runtime asset
bundling. When launching a compiled binary directly, set `TOPCOAT_DB` to
the desired database path. The run command does this automatically.

```ruby
require "rustyruby/topcoat"

source = File.read("app.rb")
puts RustyRuby::Topcoat.compile(source)
```

The returned Rust source references files in the [Cargo templates](templates).
Use the CLI to materialize the complete project.

## Declare models and associations

```ruby
class Author < ApplicationRecord
  attribute :name, :string
  has_many :books
end

class Book < ApplicationRecord
  belongs_to :author
  attribute :title, :string
  attribute :year, :integer, default: 2026
  attribute :read, :boolean, default: false, since: 2
  validates :title, presence: true, max_length: 120
  searchable :title
end
```

Each model gets an auto-incrementing ID. The supported column types are
string, signed 32-bit integer, nonnegative 64-bit integer and boolean. Names use snake case plus a
literal `s` for pluralization. Declare both sides of a one-to-many relationship.
The compiler generates a required indexed `author_id` and Toasty relation
fields. Use `includes` before reading an association.

```ruby
Book.search(query)
    .filterable(:read, unread: false, read: true, all: nil)
    .includes(:author)
    .sortable(year: :desc, title: :asc)
    .bulk_toggle(:read, label: :title, on: "Mark read", off: "Mark unread")
    .paginate(per_page: 2).each do |book|
  row key: book.id do
    strong { book.title }
    span { book.author.name }
  end
end
```

Use `where` for equality, `order(:name)` or `order(year: :desc)` for sorting,
and a positive integer for `limit`. IDs break ties. A fragment's String
argument can drive a string filter or a case-insensitive substring search.
The library also uses `Author.includes(:books)` and `author.books.each`
for the reverse traversal. The compiler checks fields, types and association
pairs before Cargo runs. Query chains execute on the server.

## Filter a list by a declared field

The library starts on **Unread**. Use **Filter** to show **Read** or **All**.
Marking a book read removes it from Unread. In All, it stays in the list
with a Read label. The author catalog always includes every book.

A fragment query can have one `filterable` clause. The first argument names
a model field. Each keyword supplies a menu label and a typed equality value.
The first choice is the default and the fallback for unknown choices.
Use `nil` to omit this predicate while keeping search and fixed `where`
conditions. For example, a task list can use
`Task.search(query).filterable(:status, all: nil, open: "To do", done: "Done")`.

Changing the filter returns to page one and preserves search and sort.
The selected filter stays active during paging and edits. The server applies
the selected condition before it counts or fetches records.

## Let the reader choose the order

In a fragment, `.sortable(year: :desc, title: :asc)` displays a **Sort by**
menu. The first field and its direction select the default. Each declared
field offers both directions, with the preferred direction listed first.
The library starts with newest books first. Sorting by title uses the
lowercased search column so capitalization does not split otherwise equal
titles. Ascending ID breaks ties in both directions.

Declare only string or integer fields on the model. Use one `sortable`
clause in place of `order`. The compiler generates a Rust match on the
menu choices with a typed Toasty expression for each. Unknown choices use
the default order. The browser supplies no SQL.

A sort change returns to the first page with the search text intact.
Paging, filtering, saving a title and marking a book read keep the selected
order. If an edit moves a book to a different page, the catalog still
shows it. Reloading the whole page restores the default selection.

## Confirm a change to selected records

Use the checkbox next to a title or **Select page**. The toolbar shows the
selected count. Choose **Mark read** or **Mark unread** there to review the
selected titles. **Cancel** keeps your selection without sending a write.
**Confirm** applies the change in one transaction. The existing row-level
**Mark read** button still acts immediately on that one book.

Declare one `bulk_toggle` per fragment, before `paginate`. It takes a
boolean field, a string field for the review labels and two button captions.
For example, a notes app could use

```ruby
Note.order(:name)
    .bulk_toggle(:pinned, label: :name, on: "Pin", off: "Unpin")
    .paginate(per_page: 10)
```

Selection is local to one displayed page. Changing the search, filter, sort
or page clears it and closes any pending review. The server runs the same
ordered query again and compares its IDs with the reviewed page before
writing. If the list has shifted, it refreshes the results and asks you to
select again. The browser represents the selection with one bit per row,
so bulk-enabled pages can contain up to 64 records. Other queries keep
their existing page limits.

## Page through an ordered query

Use `.paginate(per_page: 2)` immediately before `.each` in a fragment.
The library shows two unread books per page so the three seed books
exercise both **Next** and **Previous**. The author catalog stays complete.
Choose `.limit(10)` instead if you only need a fixed number of results.
Combining the two is a compile error.

Page navigation preserves the search text. Changing the search starts on
page one. The compiler adds ascending ID as a final sort key, including
when no explicit order is given. The server counts matching rows and
fetches the page with SQL limit and offset in one SQLite transaction.
If a rename or **Mark read** empties the last page, the list moves back to
the last valid page. Empty results show the no-match message and disable
both controls.

## SQLite storage and migrations

The default database is `.rustyruby/topcoat/<file stem>.sqlite3` beside
the source. Each generated app has its own `app.sqlite3`. Set `TOPCOAT_DB`
to override it. Relative paths start in the shell's current directory.
Generated projects ignore the database and build directory in Git.

[Generated migrations](lib/rustyruby/topcoat/migrations.rb) create tables, indexes and any initial
`seed` rows in version one. To extend an existing database, use the next
unused version across the app. For example, the library adds the `read`
column with `since: 2`. A new column requires a default for existing rows.
To add a table, put `introduced_in 3` first in its class body. Parent tables
must exist by the version that adds their children. Seed rows belong to
the version that creates the table. Specify parent seeds before children.

Toasty applies pending versions on startup. Keep applied declarations and
seeds unchanged. The [database adapter](templates/database.rs) checks migration names
against generated SQL fingerprints before applying changes and recognizes
the [original task board migration](examples/001_tasks.sql). Renaming, dropping and
rolling back columns are outside this prototype.

The Rust tests use isolated databases. To test in Chrome, launch a generated
app with `TOPCOAT_DB=:memory:` and use the browser script for its starter.
The browser tests write records. Run them on disposable data only.

## Create and complete tasks

```ruby
class Task < ApplicationRecord
  attribute :title, :string
  attribute :status, :string, default: "To do"
  validates :title, presence: true, max_length: 100
  searchable :title
end

procedure :create_task, title: String do
  Task.create(title:)
end

procedure :complete_task, id: Integer do
  Task.find(id).update(status: "Done")
end
```

Inside the results fragment, the form declares the only field sent to the
create procedure. Press Enter or click **Add task** to submit it.

```ruby
form_for :create_task do
  text_field :title, "New task"
  submit "Add task"
end
```

Inside a keyed row, a button passes the stable ID to the completion procedure.

```ruby
unless task.status == "Done"
  button("Complete") { complete_task(task.id) }
end
```

The [generated procedures](lib/rustyruby/topcoat/procedures.rb) trim titles and check the Ruby length limit in Unicode scalar values on the server.
Rejected submissions preserve the draft and display a message. A successful
write increments a fragment-local signal, which requests fresh results using
the active search. A new task outside that filter appears when you clear it.
Repeated completion is safe. An unknown ID returns an error.

A create procedure binds one String field
and supplies remaining fields through defaults or typed literals. A keyed
row can update a record of the same model by ID using literal values. Each
fragment supports one creation form. ApplicationRecord is DSL syntax.
The generated Rust uses a
Toasty model and a pooled database handle from the Topcoat context. All tabs
share one board. Other tabs see changes on their next search or reload.
Keep the demo on localhost because
it has no accounts or authorization. Reload after a network failure during a
save to check the board before retrying.

## Edit a record in place

Declare a procedure with an Integer ID followed by a String named after
the editable field. The library uses this procedure for read and unread books.

```ruby
procedure :rename_book, id: Integer, title: String do
  Book.find(id).update(title:)
end
```

Inside a fragment's keyed loop, bind the form to the current record.
This works in a keyed row or an included association such as
`author.books.each`.

```ruby
form_for :rename_book, record: book do
  text_field :title, "Book title"
  submit "Save"
end
```

**Edit** opens the saved value. **Cancel** discards the draft locally.
**Save** applies the model's validation on the server. An invalid title
stays in the field with a message next to it. A successful edit updates
the search column in the same write and refreshes the fragment. The
active search stays in place, so a renamed book may leave the filtered
reading list. The catalog still shows its new title.

The compiler accepts ordered text inputs for string and nonnegative integer fields. It checks the
procedure, model and field against the loop variable. A record ID keeps
the edit attached to the selected book even if titles are identical.

## Live search

```ruby
component :task_search do
  query = signal("")

  section do
    text_input "Search tasks", bind: query, debounce: 250
    task_results(query:)
  end
end

fragment :task_results, query: String do
  div(id: "results", "aria-live": "polite") do
    Task.search(query).each do |task|
      row key: task.id do
        strong { task.title }
        span { task.status }
      end
    end
  end
end
```

A new board starts with five tasks. Try typing `review` after incrementing
the counter. The input stays outside the fragment, so it keeps focus and the
counter keeps its value when the two matching rows arrive. Blank queries show
all rows. The search trims whitespace and matches titles case-insensitively.

The compiler emits a String signal and a Topcoat `#[shard]` with a reactive
argument. A small [browser helper](templates/debounce.js) waits for a pause in typing
before updating the signal. Omit `debounce:` or set it to zero for native
immediate input events. Positive delays are milliseconds, up to 60,000.

The compiler accepts one String parameter per fragment. A fragment may
render its parameter or iterate over a query. The compiler emits keyed
rows, a no-match message, and access to title and status. The Ruby source
declares the view. Toasty queries SQLite in ID order using a lowercased title column. The query escapes SQL wildcards to preserve literal substring search.

## Block rules

```ruby
button("Add") { count += 1 }

button "Add" do
  on_click { count += 1 }
end

button do
  span { "Inspect" }
  on_click { |event| x = event.client_x }
end
```

The first two forms emit the same native click handler. A labeled button
takes either an implicit click action or explicit events. Omit the label to
compose child elements and explicit handlers together. Use pointer events
when press and release have separate meanings. The demo clears the pressed
state on cancellation and pointer exit too.

Each Ruby component has one root element that receives forwarded attributes
and handlers. Declare signals at the start of the component. Handlers support
signal assignments, integer increments and decrements, boolean toggles, and
reading client_x and client_y. The compiler lists supported tags and events
in TAGS, UI and EVENTS. Rust checks expression types.

## Testing the package

From the package directory with the core gem installed, run
`ruby test/compiler_test.rb` and `ruby test/cli_test.rb`. The installation
check in `test/verify_install.rb` builds the gem and exercises all three starters
in an isolated directory. It needs cached Ruby dependencies and Cargo.

The optional browser suites use Chrome and playwright-core. Set NODE_PATH
to the directory containing playwright-core. Pass the URL of a disposable
starter to the matching script.

```sh
node examples/browser.cjs http://127.0.0.1:3000
node examples/library_browser.cjs http://127.0.0.1:38727
# Start with a fresh disposable SQLite file for this test.
node examples/roster_report_browser.cjs http://127.0.0.1:38748
node examples/roster_crud_browser.cjs http://127.0.0.1:38748
node examples/roster_browser.cjs http://127.0.0.1:38748
# Restart the same app with the same file, then verify persisted values.
node examples/roster_browser.cjs http://127.0.0.1:38748 --reopened
```

## Upstream files

The card and button Rust sources in `templates/` come from
[Topcoat UI](https://github.com/tokio-rs/topcoat/tree/2a3ce694b5f9b9f6541c3da79ae163348c1bcea3/examples/ui/src/components)
under the [upstream MIT license](templates/TOPCOAT-LICENSE). Cargo uses
Topcoat 0.12.1 and Toasty 0.11.0. No Topcoat Git checkout is needed.
