# GPUI Kit interaction DSL spike

**Installed package:** [`rustyruby-gpui`](../../packages/rustyruby-gpui/README.md)
now supplies `require 'rustyruby/desktop'`. Start with
[Project Desk](../../examples/project_desk/README.md) for the combined control
example. The original experiments below remain as earlier investigations.

The [reusable editor DSL](editor/README.md) now supplies schema-driven fields,
relationships and the tested edit lifecycle to both [Contacts](contacts/app.rb)
and the Ruby-only [Projects & Tasks](projects/app.rb) application. The original
low-level component experiments below remain available.

The follow-on [SQLite form spike](sqlite/README.md) loads records into reusable
components, collects exposed values on submit and verifies atomic rollback without
losing edits. It also removes the misleading Close tab control from the original
fixed-tab demo.

**Question:** Can Ruby-shaped declarations express native interaction intentions
while the adapter owns GPUI state, listeners, identity and task lifetimes?

**Finding:** The bounded subset compiles through rustyruby's existing
`program_entry` extension into a standalone GPUI Kit application. Native headless
tests exercise input, action guards, the Save shortcut, checkbox updates,
reset, independent component instances, asynchronous search, row selection,
and releasing an owner with a pending task. This establishes a working approach,
not a complete desktop framework or a wrapper for the entire Kit catalog.

## Try it

From the repository root, use Ruby 3.4 with Prism and Rust **1.100.1**:

```sh
ruby experiments/gpui_kit/launch.rb
```

This builds and opens `target/gpui-kit-spike/Ruby Intentions.app` on macOS.
To generate and run the raw binary instead:

```sh
ruby experiments/gpui_kit/build.rb
cargo +1.100.1 run --locked --manifest-path target/gpui-kit-spike/Cargo.toml
```

On the development Mac the explicit Ruby executable is
`/Users/fkchang/.rvm/wrappers/ruby-3.4.10/ruby`. The build helper emits to the ignored
`target/gpui-kit-spike` directory and copies the checked-in Cargo lock. It does
not change the default Rust toolchain. The generated binary runs without Ruby.

Edit `app.rb` and repeat the commands. The full application is 55 lines including
blank lines. Work and Personal instantiate the same profile definition with
independent state. Save changes the in-memory saved name; Reset restores it.
Nothing is written to disk. Save also responds to Command-S on macOS or Control-S
elsewhere while the component has focus. Directory performs a case-sensitive
prefix search over three example names in a background task. Selecting a result
enables Open, which updates the displayed opened name.

The fixed tabs stay present. Component disposal remains exercised directly by
the native tests; it is no longer exposed as a Close tab button.

Every desktop app installs a native application menu with Quit and a global
Command-Q binding on macOS (Control-Q elsewhere). Both invoke the same quit
action, including when an input has focus. `desktop "Title", quit: false do`
opts out of this default menu/command for a custom application shell; it does
not change the existing last-window-close behavior. Custom quit handlers and
unsaved-change confirmation are not yet exposed by this spike DSL.

## The conventions

```ruby
state :name, "Forrest"
state :saved_name, "Forrest"

action :save, enabled: -> { !@name.empty? && @name != @saved_name } do
  @saved_name = @name
end

view do
  input :name
  button :save
  text "Saved name: #{@saved_name}"
end
```

- State belongs to a component instance and uses a fixed inferred type.
- `input :name` binds the value and derives a label. Its native input entity is
  created once. Redraws do not recreate it or reset its editing state.
- Actions are named commands. `button :save` derives its label and enabled state.
  The guard also runs inside the model method, protecting keyboard/programmatic
  entry points. `:save` gets the platform shortcut by convention.
- Assignments use ordinary Ruby `@variables`. The adapter handles notifications
  and synchronizes changed values into bound controls after the action.
- Views are pure declarations; effects and state writes there are rejected.
- `resource :matches, watch: :query` watches one string state, starts once at
  construction, and restarts only when that input changes. It debounces 150 ms,
  owns its task, snapshots its input, and returns on the UI executor. A revision
  check rejects stale results even if cancellation cannot interrupt a worker.
- Resource blocks use the existing rustyruby expression compiler and return
  arrays of strings. They cannot capture the component's mutable state.
- `table :matches, selection: :selected` binds domain selection. Unique strings
  are both identity and display value in this subset; duplicates collapse to one
  row. Missing selections clear when new results arrive. Old rows remain visible
  during loading, with a Searching indicator.
- `tab "Work", :profile` instantiates a component. Switching tabs retains it.
  Background resources in hidden tabs continue running.
- `label:` on controls and `shortcut:` on actions are the current overrides.
  Theme, sizing, spacing, debounce and execution policy are convention-owned.

## Verification

```sh
ruby experiments/gpui_kit/verify.rb
ruby experiments/gpui_kit/build.rb
cargo +1.100.1 test --locked --manifest-path target/gpui-kit-spike/Cargo.toml
```

The Ruby suite has eight checks (35 assertions) for successful lowering and
source-located rejection of unknown bindings/actions/options, duplicate state,
type-changing assignments, invalid enablement and effects in a view.

Six native tests check:

1. Action guards and independent model instances.
2. Out-of-order result completion, unchanged-input suppression and empty results.
3. Real headless pointer/text/keyboard interaction, retained input identity and
   caret position, checkbox, guarded Save shortcut and Reset synchronization.
4. Independent native component entities and release after closing.
5. Release of a component while its resource task is pending.
6. Real asynchronous search completion, table selection, Open, and clearing a
   selection when the next result set is empty.

The packaged macOS app was also inspected and driven through its actual window:
typing and Command-S saved Work, Personal retained its independent initial value,
and searching for Grace, selecting the result and pressing Open displayed
`Opened: Grace Hopper`. The native accessibility tree exposed tabs, labeled input,
checkbox, disabled/enabled actions and table rows. This is a smoke check, not a
complete accessibility audit.

These are macOS checks. They do not establish Windows/Linux behavior, native IME
candidate-window behavior, accessibility completeness, or large-table performance.

## Findings and next boundary

The useful abstraction is a component owner with typed state and named actions.
Kit's controls retain editing/focus machinery; the adapter connects that machinery
to the application's values. Layout syntax is a comparatively small part of the
work. A callback must not capture a borrowed rendering context or accidentally
keep its owner alive. Stored subscriptions, weak task ownership, explicit state
updates and resource revisions make those rules concrete.

All implementation is in this directory. `binding.rb` registers the existing
entry-point extension. `compiler.rb`/`component.rb` generate native owners;
`expressions.rb` checks the small state/action expression subset;
`views.rb`/`resources.rb` lower controls and tasks. `runtime.rs` contains the
latest-result state machine. No core compiler files were changed for this spike.

The new state/action expression checker is intentionally narrow: strings,
booleans, interpolation, equality, boolean operations, `empty?`, and assignments.
Before promoting this into a package, share typed expression lowering with the
core compiler rather than growing a second Ruby compiler inside the adapter.

The native baseline is `gpui-kit = 0.13.0`, with GPUI pre 0.3.16 in the lock.
Rust 1.92 failed on `slice_as_array`; installed 1.98.1 failed on
`trim_prefix_suffix`; 1.100.1 compiled the dependency tree. Kit's pinned engine
also rejected `secondary-s`, so platform-specific shortcut spelling is generated.
Read the source for the pinned release when upstream GPUI documentation differs.

Next work should establish typed record identity, general validation and error
presentation, fallible resources and cancellation policy, parent/child events,
and meaningful native keyboard selection. This table uses Kit's composable Table
with selectable buttons; it is not the virtualized DataTable. Sorting, large-data
virtualization, arbitrary callbacks, persistence, dialogs, and the rest of the
75+ component catalog are outside this spike. Cancellation prevents future UI
updates; it does not promise to abort synchronous work already running.

The authoring direction is deliberate: keep ordinary Ruby expressions where they
are comfortable, add declarations where they remove repetitive lifecycle work,
and make conservative defaults observable. Configuration comes after that model
holds across more workflows.
