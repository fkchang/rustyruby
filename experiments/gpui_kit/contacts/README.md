# Contacts on the reusable editor DSL

Contacts now uses the [shared editor runtime](../editor/README.md). Its complete
application declaration is [app.rb](app.rb):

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

The unchanged [schema.rb](schema.rb) supplies persistence types, email uniqueness
and the normalization callback. The old contact-specific native implementation
has been removed; both Contacts and Projects & Tasks use the same lifecycle,
controls, database worker and schema lowering.

## Run

```sh
ruby experiments/gpui_kit/contacts/launch.rb
```

Or use the common launcher:

```sh
ruby experiments/gpui_kit/editor/launch.rb experiments/gpui_kit/contacts
```

Use Ruby 3.4 with Prism and Rust 1.100.1. On this Mac the Ruby executable is
`/Users/fkchang/.rvm/wrappers/ruby-3.4.10/ruby`.

Existing `target/gpui-contacts/contacts.sqlite` data is preserved. The launcher
initializes only a missing database. The packaged app remains `Ruby Contacts.app`.
An optional database path selects another file; quit an existing instance before
relaunching with a different file. This is still a local experimental bundle,
not a signed/distributable installer.

## Behavior

Search, new/edit forms, validation, Save/Revert, duplicate-tab prevention and
unsaved indicators remain. Native Save/Discard/Cancel protects tab close,
window close and Quit. Save on Quit is atomic across all dirty editors; failed
saves preserve drafts. A pending save finishes before Quit proceeds. Menus and
Command-N/S/W/Q share these operations. No deletion is included.

Refresh updates lists without replacing open drafts. External changes are
checked before updates; deliberately refresh and close/reopen a conflicted
editor to load its saved version. Revert restores the editor's own baseline.

## Verification

```sh
ruby experiments/gpui_kit/contacts/verify.rb
ruby experiments/gpui_kit/contacts/build.rb
cargo +1.100.1 test --locked --manifest-path target/gpui-contacts/Cargo.toml --target-dir target/gpui-kit-spike/target
```

The original ten behavioral tests now live in `../editor/tests/contacts.rs` and
pass against the shared runtime. The shared compiler suite covers both apps.
See the [editor guide](../editor/README.md) for the relationship proof, test
commands, snapshot boundary and remaining limits.
