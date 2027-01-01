---
name: rustyruby-gpui-component
description: Create, adapt, test or contribute GPUI Kit desktop components for RustyRuby apps using rustyrb, component.json, native Rust adapters and the Ruby desktop DSL.
---

# Build a GPUI Kit component

Use the app's compiler. In the RustyRuby checkout use `bin/rustyrb` and
add `--local` to generation for app paths. GPUI Kit component tests and
the database-backed demo use rustyruby-gpui, rustyruby-seaorm and Rust
1.100.1 on macOS. Locate the contract with
`gem contents rustyruby-gpui | grep contributing-components.md` or read
`packages/rustyruby-gpui/docs/contributing-components.md` in the checkout.

```sh
rustyrb new-gpui-kit-component priority_picker --kind field
```

Choose a supported kind from the component guide. A new field starts as a
string input. Using the name of a packaged component copies its implementation
for local editing. Inspect `component.json`, `component.rs`, `test.rs`,
`schema.rb` and `example.rb`. Change the adapter and its tests together.
Exercise user edits, invalid values, disabled state and programmatic resets.
Retain control state across renders and avoid sending a user edit on reset.
Keep the manifest file list and dependencies current.

Inside the application's `desktop` block register
`use_component :priority_picker, from: 'components/priority_picker'`.
Use `field :priority, as: :priority_picker` only with a compatible string
column. Adapt the example to the application's actual schema.

```sh
rustyrb component check components/priority_picker
rustyrb component demo components/priority_picker
rustyrb makepr components/priority_picker
```

For worker-backed components, send plain data to the UI. Keep mutable
handles on their owning thread. Release I/O locks before UI callbacks or
worker joins. Serialize writes to a shared path and test cancellation while
work is in flight. See `docs/compiler-guide.md` under Concurrency review.

Use `rustyrb map --source --compact PATH` to locate Ruby component code
without launching a window. Check allocation budgets in an isolated,
standalone policy test. Cargo-backed UI tests cannot use this meter.
Use `rustyrb check` only for a supported Ruby entry. It cannot validate the
Rust adapter or visual behavior. The component check compiles and runs native tests. Use the demo to check behavior
visually where available and report whether it was exercised. Prefer
`rustyrb cache info` to deleting build output. Checks execute trusted
bundle code. Review the manifest and local preview before sharing anything.
Only with explicit authorization to publish, add `--publish --summary TEXT`
to `makepr` for a draft PR. To hand off files locally, run
`rustyrb component export PATH --out NEW_DIRECTORY` after a passing check.
