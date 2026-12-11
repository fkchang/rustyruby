# Reusable native editor DSL

**Packaged successor:** the canonical implementation now lives in
[`packages/rustyruby-gpui`](../../../packages/rustyruby-gpui/README.md), with
`require 'rustyruby/desktop'` examples under `examples/`. The package guide owns
the current control surface and portable database defaults. The following notes
record the original extraction and its evidence; experiment commands delegate
to the package for compatibility.

Two applications now use this shared runtime: [Contacts](../contacts/app.rb) and
[Projects & Tasks](../projects/app.rb). The second application is only `app.rb`
and `schema.rb`; it contains no native application source or custom binding.

See [component coverage and priorities](component-coverage.md) for the exact
implemented surface, internal integrations and proposed next components.

```ruby
desktop "Contacts" do
  editor :contact, model: Contact do
    field :name, required: true
    field :email, format: :email
    field :notifications, label: "Receive notifications"
    actions :save, :revert
  end
end
```

The existing SeaORM Ruby schema declares persisted fields, associations and
callbacks. Field order and labels come from the app; native controls and value
types come from the schema. No explicit UI-state, subscription, task, error-field
or ownership code is needed in either application.

## Declaration size

In the measured examples, the Ruby editor declarations use **65–72% fewer tokens
than their generated Rust editor metadata**, targeting the same shared runtime.

| Application declarations | Ruby tokens | Generated Rust metadata tokens | Fewer tokens |
|---|---:|---:|---:|
| Contacts | 60 | 171 | 64.9% |
| Projects & Tasks | 92 | 329 | 72.0% |

Measured with `o200k_base`, excluding blank and standalone comment lines. Both
columns exclude schemas, persistence glue, startup and shared runtime code.
This compares actual generated declarations, not an independently optimized
handwritten Rust implementation. [Frozen sources, methodology and reproduction](comparison/README.md)
are included for documentation and blog use.

## Run either application

From the repository root with Ruby 3.4/Prism, Python 3 and Rust 1.100.1:

```sh
ruby experiments/gpui_kit/editor/launch.rb experiments/gpui_kit/contacts
ruby experiments/gpui_kit/editor/launch.rb experiments/gpui_kit/projects
```

On this Mac Ruby is `/Users/fkchang/.rvm/wrappers/ruby-3.4.10/ruby`.
An optional final argument specifies a database filename. Quit an existing app
before rebuilding/relaunching it against another database.

The shared builder emits Rust and Cargo metadata under `target/gpui-APP_NAME`.
The launcher creates a new empty SQLite database from **generated schema DDL**
only if the file does not exist. It never seeds or migrates an existing file.
Contacts retains `target/gpui-contacts/contacts.sqlite`, so the earlier contact
manager's saved data remains usable without conversion. Projects uses
`target/gpui-projects/projects.sqlite`.

On macOS the generated bundles are `Ruby Contacts.app` and
`Ruby Projects & Tasks.app`. The binaries run without Ruby or Python. These local
experiment bundles embed their generated-project default data path; portable
packaging, installation and migrations remain outside this experiment.

## Conventions

- Each editor maps to a schema model. Strings become persistent native text
  inputs, booleans checkboxes and integers text inputs with integer validation.
- `field :project` resolves a `belongs_to :project` declaration to `project_id`
  and renders a selector of saved projects. The stored value is the ID, not a
  name or row position. With no choices it asks the user to save a project first.
- The first text field titles a record by default; `title: :field_name` on
  `editor` chooses another text field. Editor names and table names supply the
  singular/plural UI labels. A field's `label:` overrides its label.
- `required: true` checks trimmed text. `format: :email` applies practical ASCII
  email validation. Non-null associations are always required. Numeric text
  remains editable while temporarily invalid, and must parse as an i64 to save.
- Save/Revert are conventional defaults; `actions :save, :revert` states them
  explicitly. Other action sets are rejected in this version.
- Every schema model has one editor, and every non-primary-key field is declared
  exactly once. Unsupported options and schema mismatches fail at the Ruby line.
- A record's tab identity is **model plus ID**. Project #1 and Task #1 are
  different tabs; opening either again selects its existing editor.
- Saved baselines advance only after commit. Revert restores the editor's last
  saved values. New records get an ID only after successful insertion.
- Native Save/Discard/Cancel protects tab close, window close and Quit. Save on
  Quit saves all dirty sessions in one transaction, even across different models.
  Failed validation or persistence keeps drafts open. Quit waits for in-flight
  database work. Command-N/S/W/Q and native menus share these operations.
- Refresh updates lists and relationship choices without overwriting drafts.
  Changing a related record's label updates selector labels while preserving IDs.
  Search includes text/integer fields and related-record titles.
- External changes are checked against the saved baseline before update; a
  conflict preserves the draft and requires deliberate refresh/reopen recovery.

## Architecture

`parser.rb` validates declarations against the existing SeaORM schema parser.
`compiler.rb` emits editor/field metadata; `database_generator.rb` lowers model
reads, creates and updates to the existing generated SeaORM row API. The native
files are shared by both apps:

- `values.rs`: schema-checked value snapshots and validation.
- `view.rs`: persistent controls, field errors and relationship selection.
- `manager.rs`: editor sessions, saved baselines, lists and async results.
- `lifecycle.rs`: native actions and protected close/quit.
- `worker.rs`: connection-bound, non-Send ORM objects on a database thread.
- `render.rs`: multi-model navigation, record list and editor composition.

Form values use tagged text/boolean values, with schema validation for integers
and references. Their snapshots can be inspected by the shared controller;
live connection-bound ORM rows never cross into GPUI. Applications are compiled
through rustyruby's existing `program_entry` extension, with no core-compiler
or SeaORM package changes for this extraction.

The earlier lower-level `component` / `expose` / `component.values` custom-submit
flow remains available in the [SQLite form spike](../sqlite/README.md). This
editor DSL supplies standard persistence actions; arbitrary Ruby custom actions
and expressions consuming an editor-session snapshot are **not yet exposed**.
The shared runtime keeps a snapshot boundary suitable for that follow-on work.

## Evidence

```sh
ruby experiments/gpui_kit/editor/verify.rb
ruby experiments/gpui_kit/editor/build.rb experiments/gpui_kit/contacts --tests
cargo +1.100.1 test --locked --manifest-path target/gpui-contacts/Cargo.toml --target-dir target/gpui-kit-spike/target
ruby experiments/gpui_kit/editor/build.rb experiments/gpui_kit/projects --tests
cargo +1.100.1 test --locked --manifest-path target/gpui-projects/Cargo.toml --target-dir target/gpui-kit-spike/target
```

The ten Contacts behavioral tests were ported to the shared runtime: search,
deduplicated tabs, creation/update/revert, validation, failed-save preservation,
Close and Quit Save/Discard/Cancel, atomic Save All, pending-save quit, external
conflicts, window-close protection and retry after a missing database.

Five tracker tests prove typed integer/reference/required-field validation,
creation through a **real native project selector**, persistence and reopen,
model-plus-ID identity, reference stability after project rename, searching by
project title, schema-specific unique errors, and atomic cross-model rollback
when a selected project is deleted externally before saving.

Both suites independently inspect SQLite with Python after mutations. All native
tests live under this shared directory, not in the second application's source.
The compiler suite checks metadata, labels/defaults and malformed declarations.

Verified results: 14 Ruby checks / 56 assertions, 10 Contacts native tests and
5 tracker native tests pass. Both packaged macOS apps were opened. Contacts
loaded the existing saved records without resetting the database. In the tracker,
native interaction created a project, selected it through the generated task
dropdown and saved a task with integer priority and completion state; an
independent SQLite read confirmed the stored project ID and values.

## Current boundaries

One window, fixed editor definitions, non-null scalar schema fields, one integer
primary key per model and saved-parent `belongs_to` selection. Unsaved related
records are not implicitly autosaved; save a new project before assigning tasks.
No deletion, migrations, nullable associations, custom validators/actions, rich
text fields or large-data virtualization yet. Shutdown guards cover normal app
commands/window close, not Force Quit; ambiguous commit outcomes after I/O failure
remain a production-hardening concern. Native verification is on macOS.
