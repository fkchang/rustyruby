# GPUI Kit coverage and proposed first component set

Inventory date: 2026-12-10. Target dependency: GPUI Kit 0.13.0.
Count component families, not every supporting struct or internally composed
primitive. These are bounded integrations, not complete bindings of each API.

## Project Desk update

The editor SDK now also packages Alert for persistent errors, Badge for styled
table values, Tooltip for field help, and Dialog for opt-in CSV review. Each
adapter ships as the bundle produced and checked by the contribution workflow.
Review confirmation applies the exact parsed snapshot and rechecks database
constraints in the write transaction.

Project Desk also packages Menu for application dropdowns and DataTable row
context menus, plus Command for a searchable command palette. These surfaces
use the same action labels, availability rules, and handlers as keyboard
shortcuts. Row context commands resolve the record under the pointer by model
and ID. Ruby action declarations compose one supported editor intent with an
optional availability predicate.

Empty presents separate states for a new record collection, a search with no
matches, and an editor with no open record. Its action slot uses the same
dispatch guards as other action surfaces. Resizable gives the record browser
and editor a pointer divider with minimum widths and a layout that lasts for
the current window session.

The packaged runtime now integrates the six additions below: Textarea,
NumberInput, Select, Combobox, DataTable and Notification. This brings the
deliberately supported families across the package and earlier spikes to twelve.
The simple Table remains in the lower-level spike; the packaged `table` declaration
uses DataTable. Internal label/root/theme helpers are not counted as new wrappers.

The canonical code is in
[`packages/rustyruby-gpui`](../../../packages/rustyruby-gpui/README.md).
The combined installed-gem example is
[`examples/project_desk`](../../../examples/project_desk/README.md).
The initial inventory and rationale below are retained as history.

## Initial coverage: six families integrated

| Family | Ruby-facing surface | Actual scope |
|---|---|---|
| Input | Low-level `input`; editor `field` for strings/integers | Persistent input state, binding, validation feedback and disabled state. Integer fields still use Input, not NumberInput. |
| Checkbox | Low-level `checkbox`; boolean editor fields | Bound boolean with label and enabled state. |
| Button | Low-level `button`; generated editor actions | Action enablement and standard editor commands. Arbitrary custom editor actions are not yet exposed. |
| Tabs | Low-level `tab`; generated editor/model tabs | Static low-level tabs and dynamic editor sessions. General nested tab composition is not exposed. |
| Table | Low-level `table` | Simple string rows and selection, using Table/Body/Row/Cell. Not DataTable or its virtualization/column API. |
| Menu | Internal relationship selector | Button + DropdownMenu + PopupMenuItem for saved-record choices. Not a general Ruby menu API, Select, or Combobox wrapper. |

Thus five families have some direct or declarative Ruby surface across the
experiments; the sixth is an internal integration. The higher-level editor
runtime does not expose all low-level component declarations in one unified DSL.

Do not inflate the count with:

- `row`, `column` and `text`: these lower to GPUI div/layout/text primitives.
- Sidebar and scrolling: currently composed from divs and overflow styles, not
  wrappers for Kit Sidebar or Scrollable.
- Native menus and Save/Discard/Cancel prompts: GPUI/OS APIs, not Kit Dialog.
- Root and theme initialization: supplied by Kit's application bootstrap.
- TableBody/Row/Cell, TabBar/Tab and popup support: counted with their family.
- Dirty state, transactions, retained drafts and protected quit: valuable
  interaction behavior, but not extra visual components.

Evidence: [low-level control lowering](../views.rb),
[low-level tabs](../compiler.rb), [schema-to-field mapping](parser.rb),
[editor fields and relationship menu](../../../packages/rustyruby-gpui/lib/rustyruby/desktop/view.rs),
[editor shell](../../../packages/rustyruby-gpui/lib/rustyruby/desktop/render.rs),
and [native quit prompts](../../../packages/rustyruby-gpui/lib/rustyruby/desktop/lifecycle.rs).

## Proposed Pareto target: twenty families

This is a prioritization hypothesis for forms, CRUD tools, settings and desktop
work utilities, not a measured claim of 80% application coverage. The component
names and available families come from the [GPUI Kit catalog](https://gpui-kit.com/component/).

| Use | Families | Why prioritize them |
|---|---|---|
| Editing values | Input, Textarea, NumberInput, Checkbox, Select, Combobox | Ordinary text, notes, numbers, booleans, finite options and searchable relationships. |
| Actions and navigation | Button, Tabs, Menu | Commands, application sections, context menus and keyboard parity. |
| Collections | Table, DataTable, VirtualList | Small tabular displays, structured data tools and long lists. |
| Feedback | Alert, Notification, Progress, Spinner, Tooltip | Errors, completion, long operations and concise contextual help. |
| Dialogs | Dialog | Custom modal forms/content beyond native confirm prompts. |
| Common additions | DatePicker, Icon | Scheduling and recognizable action/status cues. |

The layout foundation belongs alongside this set: row/column composition,
spacing, grid, scrolling and sizing. The existing editor currently fixes much
of its layout, so general composition remains work even when a control is used
internally.

## Project Desk's six additions (implemented)

1. **Textarea**: make project descriptions and notes actually multiline.
2. **NumberInput**: give priority/count fields appropriate numeric interaction.
3. **Select**: finite choices such as task status, with declared allowed values.
4. **Combobox**: searchable project/contact relationships instead of long menus.
5. **DataTable**: turn tasks into a practical sortable, keyboard-navigable view.
6. **Notification**: consistent success/failure feedback beyond a status string.

These extend the existing examples and give each new wrapper a real use case.
Kit documents [Textarea](https://gpui-kit.com/component/textarea/),
[NumberInput](https://gpui-kit.com/component/number-input/),
[Combobox](https://gpui-kit.com/component/combobox/), and
[DataTable](https://gpui-kit.com/component/data-table/); their complete APIs are
larger than the initial DSL surfaces should be.

The installed-gem `require "rustyruby/desktop"` workflow and runnable `examples/`
applications are delivered with this increment.

## What counts as a finished wrapper

It should support a useful Ruby declaration and the shared interaction contract:
value ownership/binding where relevant, identity, enabled/read-only behavior,
validation and errors, focus and keyboard interaction, and appropriate callbacks.
Give it a native behavioral test and an installed-package example. Merely
constructing a Rust control does not make its behavior available to Ruby authors.

Higher-level declarations express intent and choose a suitable native control
by convention. `field :description, multiline: true` and
`field :project, searchable: true` are now supported by the packaged editor DSL.

Docking, code editors, rich text, trees, charts, media, advanced animation and
specialized inputs should follow a concrete application need. DatePicker also
requires an explicit date/storage/validation policy; displaying the picker alone
is insufficient.
