# rustyruby-gpui

Write native GPUI Kit applications in a Ruby editor DSL. Ordinary Bundler
`require` resolution loads the compiler binding; the resulting executable runs
without Ruby or Python. This is an experimental, locally installable package,
not a published RubyGems release.

The desktop DSL draws inspiration from
[StreamWeaver](https://github.com/fkchang/stream_weaver), where Ruby blocks
describe a web interface. Here, an `editor` block describes a native form.
For example, `field :notes, multiline: true` gives the user room to write,
while `field :status, options: %w[Planned Active Done]` gives them a choice
of three values. GPUI Kit supplies the controls.

Text fields use the [platform keymap](docs/text-keymaps.md) by default.
Use `field :notes, multiline: true, keymap: :emacs` to opt in for one field.

```ruby
require 'rustyruby/desktop'

desktop 'Project Desk' do
  import_csv Task, review_dialog: true

  editor :project, model: Project do
    field :name, required: true
    field :description, multiline: true
    table :name
    actions :save, :revert
  end

  editor :task, model: Task do
    field :title, required: true
    field :notes, multiline: true
    field :project, searchable: true
    field :status, options: %w[Planned Active Done]
    field :priority, min: 1, max: 5, tooltip: '1 is highest priority.'
    table :title, :project, :status, :priority
    column :status, as: :badge, tones: { Planned: :neutral, Active: :info, Done: :success }
  end
end
```

`schema.rb` beside the app's Gemfile declares models with the existing
`rustyruby-seaorm` schema syntax. A `belongs_to :project` and integer
`project_id` make `field :project` a relationship picker. Declare every model's
non-primary-key field exactly once. See the repository's `examples/project_desk`
for a complete app and schema, plus `desktop_contacts` and `desktop_projects`
for the smaller applications.

## Install locally and run

Use Ruby 3.4+, Prism 1.9.0 and Rust 1.100.1. The examples include a
`rust-toolchain.toml`; run commands from their directory so rustup selects it.
Native platform build tools are required. This package was verified on macOS.

Until publication, build/install the local gems from the repository root:

```sh
mkdir -p target/desktop-gems
gem build rustyruby.gemspec --output target/desktop-gems/rustyruby-0.0.1.gem
(cd packages/rustyruby-seaorm && gem build rustyruby-seaorm.gemspec --output ../../target/desktop-gems/rustyruby-seaorm-0.1.0.gem)
(cd packages/rustyruby-gpui && gem build rustyruby-gpui.gemspec --output ../../target/desktop-gems/rustyruby-gpui-0.1.0.gem)
gem install --local --no-document target/desktop-gems/rustyruby-0.0.1.gem target/desktop-gems/rustyruby-seaorm-0.1.0.gem target/desktop-gems/rustyruby-gpui-0.1.0.gem
```

Database editors need both `gem 'rustyruby-gpui', '= 0.1.0'` and
`gem 'rustyruby-seaorm', '= 0.1.0'` in the Gemfile. Then run

```sh
bundle install --local
bundle exec rustyrb app.rb
```

Or build an explicit binary, then run it without rebuilding:

```sh
bundle exec rustyrb build app.rb --out project-desk
./project-desk
```

There are no checkout bindings, `--plugin` flags or special compiler entry points
in application source. Commit the Bundler lock and generated `rustyruby-locks/`
files. Example locks are provided. Native compilation can take substantial time;
run the built binary directly for subsequent launches.

On macOS, package through the same installed compiler:

```sh
bundle exec rustyrb-desktop app.rb --out 'Project Desk.app'
open 'Project Desk.app'
```

The packaging command refuses to overwrite an existing bundle. Bundles are local
and unsigned; distribution/signing is separate work.

## Controls and behavior

| Declaration | Kit control / behavior |
|---|---|
| String field | Input |
| `multiline: true` | Textarea with retained multiline editing state |
| `as: :code_editor, language: :ruby` | Multiline Ruby source with native syntax highlighting |
| Integer field; optional `min:` / `max:` | NumberInput; exact i64 stepping and save-time bounds validation |
| Boolean field | Checkbox |
| `options: %w[...]` | Select; first option is the initial value; only declared values may be saved |
| `belongs_to` field | Saved-record relationship menu |
| Association with `searchable: true` | Combobox; search labels, persist IDs |
| `table :field, ...` | DataTable with typed sorting, keyboard row selection, double-click or Enter to open |
| `column :status, as: :badge, tones: { Done: :success }` | Kit Badge and the original cell label |
| `tooltip: 'Help text'` | Kit Tooltip on a field help button, with a keyboard-openable help popover |
| Successful/failed database save | Kit Notification and a persistent Kit Alert for errors |
| `import_csv Task, review_dialog: true` | CSV preview and validation in a Kit Dialog, then explicit confirmation |

Select and Combobox support keyboard navigation. NumberInput's Up/Down and step
buttons use checked integer arithmetic; incomplete numeric text stays editable
but cannot be saved. Numeric bounds are checked again at the persistence boundary.
Table selection follows model/record identity through sorting and refresh.
Sort using a header's labeled sort button; Kit cycles unsorted, descending,
ascending. Long tables use Kit's virtualized rendering, with loaded records held
in memory; database pagination is not implemented.

`import_csv Task` imports transactionally as soon as the file is selected.
`review_dialog: true` first previews the parsed file and enables Import only
when validation passes. Confirmation uses the reviewed snapshot and rechecks
database constraints inside the write transaction. Both modes use the packaged
Progress and Spinner unless the app names other activity adapters.

With a DataTable focused, Alt-1 through Alt-9 (Option on macOS) cycles the
corresponding displayed column through descending, ascending, and ID order.
Arrow keys select a row, and Enter opens it. Closing the active editor returns
focus to the selected table row when it remains visible.

### Menus and commands

Declare an action once and refer to its ID in menus and table context menus.
The command palette can search the same registry. Put these declarations inside
the `desktop` block.

```ruby
action :new_task, label: 'New task', shortcut: 'primary-n' do
  new_record :task
end
menu 'Tasks', actions: [:new_task, :save, :import_csv]
command_palette shortcut: 'primary-k'
```

The example assumes a task editor and `import_csv Task`. In a table editor,
use `context_menu actions: [:open_selected]` to open the row under the pointer.
Menus and the palette show unavailable actions as disabled. Activation checks
current availability and record identity again. The palette filters by label
or action ID. Enter confirms the selection. Escape dismisses the palette and
restores the previous focus. `primary-` means Command on macOS and Control elsewhere.

An `action` block accepts one of `new_record :editor_name`, `save`, `revert`,
`open_selected`, `close_tab`, or `import_csv`. An optional
`enabled:` predicate can require `:ready`, `:dirty`, `:selected`, or `:editor`
in addition to the operation's normal availability checks.

### Empty states and panel sizes

The desktop editor shows distinct messages when a model has no records, a
search returns no matches, or no record editor is open. A first-use state can
create a record, and a search-empty state can clear the search. Loading and
database failures retain their own feedback.

Override `:no_records` or `:no_results` inside an editor with `empty_state`.
Specify `title:`, `description:`, and, optionally, `action:` with a registered
action suitable for that state. For example, `action: :new_task` can create
the first task for the task editor.

Add `resizable_panels :records, :editor` inside `desktop` to enable a draggable
horizontal divider. The browser starts at a comfortable width and both panels
have minimum widths. The split is retained while switching models and editor
tabs in the same window. Resizing the window redistributes space between the
two panels. A new session starts with the default split.

Declare `virtual_list :title, icon: :file_code` inside an editor to use a
virtualized record browser with a plain text label field. Arrow keys move the
selection while the list has focus. Enter and a click open a record. Search
keeps the selected identity and prevents opening a record hidden by the query.
Each model keeps its scroll position for the current window. Search filters
the records in memory, and Kit builds widgets only for the visible range.
Use `empty_state :no_records, icon: :folder_open` to add a decorative icon to
the empty state. Virtual lists and tables are alternate record browsers.

Save/Revert, stable editor tabs, dirty tracking and native Save/Discard/Cancel
prompts are conventional defaults. Quit waits for an in-flight save. Save on
Quit is atomic across dirty models; failure preserves edits. Native menus and
Command-N/S/W/Q (Control variants elsewhere) share these operations. No deletion.

## Database lifecycle

First launch creates a new database natively from the compiled schema if the
file is absent. Existing files are never reset, migrated or silently initialized.
Schema/query errors stay visible and recoverable in the UI.

Default macOS data lives under `~/Library/Application Support/rustyruby/` in a
stable title-derived app directory. The Unix fallback is `$XDG_DATA_HOME` or
`~/.local/share/rustyruby/`. No build-directory path is embedded in the program.
New app data uses the `rustyruby` directory. When the new database is absent,
an existing database under the old `ruby2rust` directory is reused in place;
the rename does not copy or migrate databases. An explicit database path wins.

Override the file with `RUSTYRUBY_DATABASE` (or the legacy `RUBY2RUST_DATABASE`) or:

```sh
./project-desk --database /absolute/path/work.sqlite
./project-desk --database /absolute/path/work.sqlite --init-db
```

`--init-db` performs initialization without opening a window and prints the path.
It leaves an existing database untouched. A new project must be saved before
assigning it to a task. External-edit conflicts preserve the draft and require
deliberate refresh/reopen recovery. Force Quit and ambiguous commit outcomes after
I/O failure are outside the normal close/quit guarantee.

## Compact declarations

Frozen pre-package editor measurements illustrate the DSL's authoring surface:

| Application declarations | Ruby tokens | Generated Rust metadata tokens | Fewer tokens |
|---|---:|---:|---:|
| Contacts | 60 | 171 | 64.9% |
| Projects & Tasks | 92 | 329 | 72.0% |

These are December 10, 2026 snapshots using `o200k_base`, excluding blank and
standalone comment lines, schemas and shared runtime code. Current package output
has evolved. This is a generated-declaration comparison, not a handwritten-Rust
benchmark. [Frozen sources and reproducible evidence](docs/comparison/README.md)
are included in the gem.

## Verification and limits

`spec/verify_gpui_package.rb` builds and installs the gems into an isolated gem
home, copies Project Desk outside the checkout, compiles it with the installed
CLI, and checks native database initialization and preservation of existing data.
`spec/verify_gpui_controls.rb PATH_TO_RECEIPT_DIRECTORY` exercises the emitted
installed-package app with real Kit controls, including bounds, popup keyboard
selection, sorting/identity, multiline persistence and notifications.

Verified on the development Mac: 21 DSL checks / 91 assertions, six installed-
package native control tests, and the previous ten Contacts plus five Projects
native tests passed. The ordinary installed CLI built a copied app outside the
checkout; native initialization preserved existing rows on a repeated run. The
installed `rustyrb-desktop` command built the bundle used for manual UI checks.

The package owns the canonical generator and Rust support under
`lib/rustyruby/desktop/`. Experiment entry points delegate here. The supported
surface is the editor DSL, not arbitrary CRuby execution or every GPUI Kit API.
Custom editor actions, migrations, nullable relationships, date types and
large-database pagination remain future work. Rust dependency versions are pinned
to GPUI Kit 0.13.0, SeaORM 2.0.4 and Tokio 1.54.1.

## Extend the DSL

Use `rustyrb g gpui-kit-component NAME` to create a local native adapter, then
check, demo and export the same bundle for an upstream PR. The core gem also
provides `rustyrb g ruby-feature NAME` for compiler conversion plugins.
See [the contributor workflow](docs/contributing-components.md) for contracts,
repository destinations and verification limits.
