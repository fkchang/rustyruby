# Project Desk

One Ruby-authored native app combines GPUI Kit Textarea, NumberInput, Select,
Combobox, DataTable, Notification, DatePicker, Progress and Spinner through `require 'rustyruby/desktop'`.

Install the local gems using the [package guide](../../packages/rustyruby-gpui/README.md),
then run from this directory:

```sh
bundle install --local
bundle exec rustyrb app.rb
```

Use Ruby 3.4+; the included rustup file selects the verified Rust 1.100.1 toolchain.
The first run creates an empty database natively in the app's user-data directory.
It does not depend on Python, the source checkout or the experiment launcher at
runtime. Existing databases are not migrated or replaced.

1. Create a project. Its description accepts multiple lines.
2. Switch to Tasks and create a task. Enter multiline notes, search for a saved
   project, select a status, set priority between 1 and 5, and choose an optional due date.
3. Save. A notification confirms the result; database failures leave edits intact.
4. Sort through the table header's sort button. Use arrow keys to select a row,
   then Enter or Open selected; double-click also opens it.
5. Close a dirty editor or quit to exercise Save/Discard/Cancel.

The application source is [app.rb](app.rb); persistence is declared in
[schema.rb](schema.rb). The Gemfile has no source-checkout paths. Bundler and Cargo
locks accompany the example so the installed-gem workflow is reproducible.

For repeated launches without rebuilding:

```sh
bundle exec rustyrb build app.rb --out project-desk
./project-desk
```

For an explicit database, pass `--database /absolute/path/work.sqlite` to the
binary. `--init-db` initializes without opening the UI and prints its location.
On macOS, `bundle exec rustyrb-desktop app.rb --out 'Project Desk.app'` creates
an unsigned local app bundle through the ordinary installed compiler.

## CSV import

Choose **Import CSV** (Cmd-I on macOS) and select `sample_tasks.csv` after creating
a project with ID 1, or adjust its `project_id` values to your saved projects.
Headers use writable database column names. Quoted commas/newlines and UTF-8 are
supported; optional omitted values use editor defaults. Dates are ISO
`YYYY-MM-DD`. Imports append new tasks; they do not update existing ones.

The entire file is one transaction. Validation, a failed insert or cancellation
rolls it back. Open drafts remain intact. Progress reflects work inside the
transaction and reaches 100% after commit. Cancellation arriving after commit
cannot undo a completed import. Files are limited to 16 MiB and 10,000 records.

These three controls were built through the
[component contribution workflow](../../packages/rustyruby-gpui/docs/contributing-components.md).

## Updating an older Project Desk database

Close the app, then run the one-time development migration:

```sh
python3 migrations/add_due_on.py /absolute/path/work.sqlite
```

It checks the expected old schema, creates a timestamped SQLite backup, adds the
optional date column, and verifies existing task values before committing.
Repeating it is a no-op. Python is needed only for this explicit development
migration, not for the native app. Fresh databases need no migration.
