# Build locally, contribute the same bundle

From an application directory:

```sh
rustyrb new-gpui-kit-component date_picker
```

This copies the packaged DatePicker into `components/date_picker` for editing.
A new name generates a working text-input adapter with a schema, example and
native test. `--kind` accepts `field`, `activity`, `display`, `decorator`, `dialog`,
`menu`, `command_palette`, `empty`, `resizable`, `virtual_list`, and `icon`.

```ruby
desktop 'Project Desk' do
  use_component :date_picker, from: 'components/date_picker'
  editor :task, model: Task do
    field :title, required: true
    field :due_on, as: :date_picker
  end
end
```

Declare `due_on` as a string in the schema. Local imports explicitly override a
packaged component with the same name. Without `use_component`, the packaged
adapter is selected. These bundles contain executable Rust and tests; use trusted
source.

From the generated bundle directory:

```sh
rustyrb component demo .
rustyrb component check .
rustyrb component export . --out /tmp/date-picker-contribution
```

`demo` opens a temporary native sample. `check` compiles the sample and runs its
native tests using Rust 1.100.1. Export requires an unchanged checked bundle and
writes the upstream directory tree, `PR.md`, and a source-hash receipt. Review the
files, copy the tree into a RustyRuby checkout, run repository checks, and open a
draft PR. These commands do not push or create a remote PR.

Inside the RustyRuby repository, generation defaults to
`packages/rustyruby-gpui/lib/rustyruby/desktop/components/NAME`. Use `--local` for
an app-local bundle, or `--directory experiments/components` for experiments.
Existing directories are never overwritten.

## Open a draft PR from the bundle

Run `rustyrb makepr .` from a trusted component or feature directory to
recheck and preview the declared files. With Git and an authenticated
GitHub CLI, use `rustyrb makepr . --publish --summary "Describe your change"`
to submit them from a temporary clone. Review the manifest before publishing.
Your app stays local. For database-backed component demos and checks,
install both GPUI and SeaORM.

## Version 1 contract

`component.json` declares the name, kind, Rust dependency requirements, and every
file to export. Field adapters currently bind string values. They implement
`create`, `validate`, and the `FieldControl` trait in `component_api.rs`:

- Retain native state and subscriptions for the control's lifetime.
- Report user edits through the supplied callback.
- Load/revert with `set_value` without emitting user edits.
- Honor the `enabled` argument during rendering.
- Validate before persistence; use an empty string for an optional unset value.

Implement `set_editing` when a control needs to apply an editing lock before
its next render. A language-aware field bundle lists its accepted symbols in
`languages`. The DSL passes the selected name and the text keymap through
`FieldSpec`. Use `gpui_features` in the manifest to request additional Kit
features only for apps that use the bundle. This option requires building
the updated core and GPUI gems together.

Activity renderers receive running/current/total/label values. Project Desk's
import worker owns the transaction, cancellation, and progress. The progress
adapter shows 100% only after a successful commit.

| Kind | Contract | Ruby use |
|---|---|---|
| `display` | `render` receives an element ID, title, text, and a semantic tone. | `feedback :alert` or `column :status, as: :badge, tones: { Done: :success }` |
| `decorator` | `decorate` wraps the supplied element while preserving its interaction and focus. | `field :priority, tooltip: '1 is highest priority.'` with optional `tooltip_component:` |
| `dialog` | `open` renders the supplied body and delegates confirmation and cancellation to the request callbacks. Honor `can_confirm` for pointer and keyboard activation. | `import_csv Task, review_dialog: true` with optional `dialog:` |
| `menu` | `render` builds a dropdown trigger. `build` fills the Kit popup used by both dropdown and context menus. | `menu 'Tasks', actions: [:new_task, :save]` and editor `context_menu actions: [:open_selected]` |
| `command_palette` | `open` presents the live action provider in a modal, reports dismissal, and returns the dialog ID. | `command_palette shortcut: 'primary-k'` |
| `empty` | `render` presents the supplied title, optional description, content slot, and action. The app decides when it is shown. | `empty_state :no_records, title: 'No tasks yet'` |
| `resizable` | `create` retains the panel state for the window. `render` places the two named regions, keeping their minimum widths and previously resized split. | `resizable_panels :records, :editor` |
| `virtual_list` | `create` retains a per-model viewport. `render` requests the visible row range from the host. | `virtual_list :title, icon: :file_code` |
| `icon` | `build` returns a native Kit icon by one of the names declared in manifest `icons`. | `empty_state :no_records, icon: :folder_open` |
| `record_details` | `details` returns labeled values derived from the saved record. | `editor :crew_member, model: CrewMember, details: :roster_computed` |

Set `record_conditions` to `true` in a `record_details` manifest to also
export `highlights(&Values) -> RecordHighlights` and
`validate_record(&Values) -> RecordErrors`. Highlights return labels and
tones from saved values. Validation returns stored field names and error
messages from a draft that passed field-level checks. GPUI uses the
messages during editing, CSV review, and before a database write. Keep
these functions free of side effects because they may run during rendering
or on the database worker.

The desktop DSL can group an editor's declared fields with
`section 'Identity', fields: [:name, :role]`. When an editor uses sections,
place each field exactly once. The declaration order in `table` controls
the displayed columns. Use `search_label:` to name the search input and
`search_fields:` to limit matches to selected fields. The optional desktop
`title:` changes the window title and sidebar heading while the positional
application name still determines its default data location.

A record details manifest can also declare `record_report: true`. Export
`report_includes(&Values, &str) -> bool` for the `all`, `overtime`, and
`regular` choices, and `report_lines(&[&Values], bool) -> Vec<String>` for
the selected grouping state. The host supplies saved values after search
and filtering. Return the overall line first, including on an empty input,
then any grouped lines. Declare `report 'Shift report', component: :roster_computed,
group_label: 'Department', filter_label: 'Overtime'` inside the editor to
show the report and its controls.

Columns support `neutral`, `info`, `success`, `warning`, and `danger` tones.
Unmapped labels use `neutral` and retain their original sorting and accessible
text. Alerts are the default error display. CSV review is opt-in. The runtime
owns the exact reviewed snapshot, validation, and transaction. Dialog adapters
present the request and deliver a single confirm or cancel action.

Menu and palette adapters receive entries from an `ActionItems` provider. Each
entry includes a stable ID, label, optional shortcut, current availability, and
guarded dispatch. Read the provider when presenting items. On activation, use
`current_action` to resolve the displayed entry's ID and verify availability
again. The app applies its own current checks to the dispatched action. Close
the palette dialog and call its dismissal callback before dispatching a command,
so the command can open its own modal or prompt.

Empty and resizable adapters share `ContentSlot`, a stable slot name and a
native element supplied by the app. An Empty adapter takes an optional slot for
supporting content and resolves an optional action again at activation. A
Resizable adapter takes the `records` and `editor` slots, renders the current
children, and retains only the split layout state. Keep the same control across
redraws so resizing and navigation preserve the app's editor entities and focus.

Use `component:` to select a custom virtual list bundle. On virtual lists and
empty states, `icon_component:` selects a custom icon bundle when `icon:` is
present. The default Icon bundle supports `:file_code` and `:folder_open`.
Keep the host's text label, since the icons are decorative. The desktop runtime
owns the matching records and validates the selected identity before opening it.

## Ruby features

The core gem also provides:

```sh
rustyrb new-ruby-feature integer_itself
cd rustyrb_features/integer_itself
rustyrb feature check .
rustyrb feature export . --out /tmp/integer-itself-contribution
```

The seed implements `Integer#itself` through the existing conversion-plugin API.
Replace its binding and example with the intended behavior. `check` compares
CRuby and compiled-native stdout and requires successful exits. Add meaningful
boundary examples; grammar changes, diagnostics and type-system behavior still
need compiler changes and repository acceptance tests.

Try an app with `rustyrb run --plugin binding.rb example.rb`. In the repository,
features default to `lib/rustyruby/features/NAME`; `--local` and `--directory`
work as they do for components. Export prepares that same upstream path.
