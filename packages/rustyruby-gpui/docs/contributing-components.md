# Build locally, contribute the same bundle

From an application directory:

```sh
rustyrb g gpui-kit-component date_picker
```

This copies the packaged DatePicker into `components/date_picker` for editing.
A new name generates a working text-input adapter, with a schema, example and
native test. Use `--kind activity` for a progress/status renderer.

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

## Version 1 contract

`component.json` declares the name, kind, Rust dependency requirements, and every
file to export. Field adapters currently bind string values. They implement
`create`, `validate`, and the `FieldControl` trait in `component_api.rs`:

- Retain native state and subscriptions for the control's lifetime.
- Report user edits through the supplied callback.
- Load/revert with `set_value` without emitting user edits.
- Honor the `enabled` argument during rendering.
- Validate before persistence; use an empty string for an optional unset value.

Activity renderers receive running/current/total/label values and render them.
They do not own or start background work. Project Desk's import worker owns its
transaction, cancellation and progress. The progress adapter shows 100% only
after a successful commit.

This first contract covers field and activity adapters. Containers, multi-value
controls and new interaction semantics may require extending the SDK contract.
The generator creates an adapter scaffold; it does not infer behavior from a
component name.

## Ruby features

The core gem also provides:

```sh
rustyrb g ruby-feature integer_itself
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
