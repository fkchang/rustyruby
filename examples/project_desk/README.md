# Project Desk

Project Desk is a Ruby-authored native app built with GPUI Kit through
`require 'rustyruby/desktop'`.

The [StreamWeaver](https://github.com/fkchang/stream_weaver) influence is
easy to spot in [the task editor](app.rb). Look for `field :status` and
`column :status`. The first gives you a list of choices when you edit a task.
The second shows the same value as a colored badge in the table.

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
2. Choose **Tasks → New task** or press Cmd-N (Ctrl-N on other platforms).
   Enter multiline notes, search for a saved
   project, select a status, set priority between 1 and 5, and choose an optional due date.
   Hover over the priority help button or activate it with the keyboard for guidance.
3. Save. A notification confirms the result. A persistent alert explains a
   failure while leaving edits intact.
4. Sort through the table header's sort button. Use arrow keys to select a row,
   then Enter or Open selected. Double-click or right-click a task row and
   choose **Open selected** to open that row. Status badges keep
   the same labels in the table while giving each status its own tone.
5. Close a dirty editor or quit to exercise Save/Discard/Cancel.
6. Press Cmd-K (Ctrl-K on other platforms) to open the command palette. Type
   part of a command label, select a result with the arrow keys, and press
   Enter. Escape returns focus to where you opened the palette.
7. Drag the divider between the record browser and editor to change their
   widths. The layout keeps that adjustment for the current window session.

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

## Shared actions

The **Tasks** menu, task-row context menu, command palette, and shortcuts all
use the same action declarations. **New task** opens a Task draft even when
the Projects tab is selected. The task context menu opens the row you clicked,
including after sorting or filtering. Save is available for dirty drafts.

```ruby
action :new_task, label: 'New task', shortcut: 'primary-n' do
  new_record :task
end
menu 'Tasks', actions: [:new_task, :save, :import_csv]
command_palette shortcut: 'primary-k'
```

Inside the Task editor, `context_menu actions: [:open_selected]` adds the row
action. An action block takes one editor intent with literal arguments.
Supported intents are `new_record :editor`, `save`, `revert`, `open_selected`,
`close_tab`, `import_csv`, and `clear_search`. An optional `enabled:` accepts `:ready`,
`:dirty`, `:selected`, or `:editor` and adds a requirement to the action's usual
availability. `primary-` uses Cmd on macOS and Ctrl elsewhere. A declared
shortcut can replace an implicit application shortcut like `primary-n`; Quit,
Close tab, and standard text-editing shortcuts are reserved.

## Empty states and panel layout

A fresh record browser offers **New project** or **New task**. If a search
finds no matches, **Clear search** brings back the records and restores a
previous row selection. The editor explains what belongs there until you open
or create a record. Loading and read errors use their own status and retry
controls.

Project Desk opts in to pointer resizing with an app-level declaration.

```ruby
resizable_panels :records, :editor
```

The divider keeps both panes usable. Resizing preserves open drafts and the
focused control. Widths can adjust when the window itself changes size.

Inside an editor, customize the empty presentation with `empty_state`.

```ruby
empty_state :no_records, title: 'No tasks yet',
  description: 'Create a task to start planning.', action: :new_task
```

The supported record states are `:no_records` and `:no_results`. Their action
slots accept the matching create-record and clear-search intents, respectively.

## CSV import

Choose **Import tasks CSV…** (Cmd-I on macOS) and select `sample_tasks.csv` after creating
a project with ID 1, or adjust its `project_id` values to your saved projects.
Headers use writable database column names. Quoted commas/newlines and UTF-8 are
supported; optional omitted values use editor defaults. Dates are ISO
`YYYY-MM-DD`. Imports append new tasks; they do not update existing ones.

The review dialog shows the record count, a sample of parsed rows, and any
validation issues. Choose **Import** to write the exact reviewed data, or
**Cancel** to leave the database alone. Validation issues disable Import. The
database rechecks its constraints inside one transaction. Failed inserts and
cancellation before commit roll back the entire import. Open drafts remain
intact, and progress reaches 100% after commit. Files are limited to 16 MiB
and 10,000 records.

DatePicker, Progress, Spinner, Alert, Badge, Tooltip, Dialog, Menu, Command,
Empty, and Resizable are available
through the [component contribution workflow](../../packages/rustyruby-gpui/docs/contributing-components.md).

## Updating an older Project Desk database

Close the app, then run the one-time development migration:

```sh
python3 migrations/add_due_on.py /absolute/path/work.sqlite
```

It checks the expected old schema, creates a timestamped SQLite backup, adds the
optional date column, and verifies existing task values before committing.
Repeating it is a no-op. Python is needed only for this explicit development
migration, not for the native app. Fresh databases need no migration.
