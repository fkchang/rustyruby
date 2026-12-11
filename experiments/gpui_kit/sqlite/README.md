# SQLite forms with collected component values

This extends the GPUI Kit spike with two database-backed profile tabs and one
atomic submit. It proves the HTML-form-style workflow: load component state,
edit it locally, collect exposed values on Submit, and persist them together.

## Authoring

The complete application is [app.rb](app.rb), with the existing SeaORM schema
syntax in [schema.rb](schema.rb). The connection between record and view is:

```ruby
record :work, Profile.find(1)
record :personal, Profile.find(2)

tab "Work", :profile, work, as: :work_form
tab "Personal", :profile, personal, as: :personal_form

submit "Save both profiles" do
  save work, from: work_form.values
  save personal, from: personal_form.values
end
```

The profile declares `expose :name, :email, :notifications`. `values` reads a
typed snapshot of those fields; it does not grant access to every private
instance variable. A generated `load_values` operation supplies initial and
committed values while preserving the native widget entities. General Ruby
expressions consuming `values`, partial updates, and a public Ruby setter API
remain future work; this spike supports the explicit submit declarations above.

Each tab owns its editable state. The parent owns the last committed baseline
and collects current values only when submitting. This is an alternative to
parent-owned shared drafts, not a requirement that every application use one
state ownership pattern. The two approaches can share this typed value boundary.

## Run

Use Ruby 3.4 with Prism and the installed Rust 1.100.1 toolchain:

```sh
ruby experiments/gpui_kit/sqlite/launch.rb
```

The launcher creates a **new demo database only if the file does not exist**,
builds, and opens `target/gpui-sqlite-spike/SQLite Profiles.app` on macOS. It uses
`target/gpui-sqlite-spike/profiles.sqlite` by default. Pass an absolute SQLite file
as the optional argument to use a different fixture. Existing files are never
seeded or migrated. Quit an already-open copy before relaunching with another file.

On this Mac the Ruby executable is
`/Users/fkchang/.rvm/wrappers/ruby-3.4.10/ruby`. Python 3 is used only to create
demo fixtures and independently inspect test databases. The native application
uses SeaORM and runs without Ruby or Python.

For raw execution:

```sh
ruby experiments/gpui_kit/sqlite/build.rb
cargo +1.100.1 build --locked --manifest-path target/gpui-sqlite-spike/Cargo.toml --target-dir target/gpui-kit-spike/target
target/gpui-kit-spike/target/debug/rustyruby_profiles /absolute/path/to/profiles.sqlite
```

The generated binary refuses a missing database instead of creating an empty
file. Missing files, missing tables/records and save errors appear in the form.
Initial load errors currently require reopening after the underlying issue is
fixed. This is not a migration or database administration interface.

## Try the failure

1. Edit both names. Give Work ` SHARED@example.test ` and Personal
   `shared@example.test` as their emails.
2. Press Save both profiles. The existing `before_save` hook normalizes Work's
   email, its UPDATE succeeds inside the transaction, and Personal's UPDATE
   violates the real unique constraint.
3. The transaction rolls back. Both edited forms remain intact and editable,
   including Work's original spaces/capitalization. Neither saved baseline is
   advanced.
4. Change Personal's email to ` PERSONAL.NEW@example.test ` and submit again.
   Both rows commit. The UI receives normalized saved values and becomes clean.

Fixed tabs have no Close control. Submission temporarily disables all bound
inputs and guards repeated submission, including programmatic calls. Switching
tabs remains possible. The dirty indicator covers every tab, not just the one
currently visible.

The app has a native Quit menu and Command-Q on macOS (Control-Q elsewhere),
provided by the shared desktop defaults. `desktop "Title", quit: false do`
opts out for custom application shells. Quit does not autosave or prompt for
unsaved changes; transaction/shutdown limits below still apply.

## Runtime connection

The existing SeaORM `RubySchema` and `Runtime` generators produce the actual
entities, setters, `save_in_place`, callbacks, connection validation and
transaction leases. This experiment does not implement a parallel SQL writer or
modify the SeaORM package/core compiler.

Its non-Send connection-bound rows and current-thread Tokio runtime stay on one
dedicated database thread. GPUI sends owned value snapshots through a channel;
it asynchronously receives owned records or structured errors. The UI thread
never calls `block_on`, and connection-bound records never cross threads.

All saves run in one transaction, in declaration order. Success is returned only
after commit. Failed saves explicitly await rollback before returning the error.
The first saved row's temporary model may be marked clean inside the worker, but
no component or committed baseline is updated until the whole commit succeeds.

Closing the application is not transaction cancellation: an accepted worker
request may still commit even if its UI receiver disappears. A commit failure is
reported as unconfirmed, rather than falsely asserting rollback. Retrying an
uncertain commit, graceful app shutdown during submit, and external-edit conflict
detection are unresolved production concerns.

## Evidence

```sh
ruby experiments/gpui_kit/sqlite/verify.rb
ruby experiments/gpui_kit/sqlite/build.rb
cargo +1.100.1 test --locked --manifest-path target/gpui-sqlite-spike/Cargo.toml --target-dir target/gpui-kit-spike/target
```

Seven Ruby checks / 30 assertions verify lowering and reject wrong field types,
unexposed fields, mismatched component-to-record assignments, unknown component
references, duplicate saves and omitted saves.

Three native tests cover:

- **Full two-tab workflow:** actual Kit text input and checkbox interaction,
  collection of both tabs, controls locked while pending, first UPDATE completed,
  second UPDATE failed with a constraint error, rollback independently verified
  through Python's SQLite connection, exact edit/baseline preservation, correction,
  successful retry, callback-normalized values and clean state. A transactional
  audit trigger verifies its effects also roll back and that double submission
  produces exactly one committed update per record.
- **First-save failure:** zero completed writes and the second record untouched.
- **Missing database:** recoverable displayed state, editing disabled, no file
  silently created.

Tests use fresh temporary databases. `fixture.py read PATH` is an independent
read-only SQLite inspection command; `fixture.py audit PATH` reads the fixture's
update audit. Native GUI tests enable GPUI's real-I/O/parking mode because the
database worker runs on a real OS thread. The default deterministic scheduler
rejects that cross-thread wakeup, even when assertions happen to pass.

The packaged macOS app was also exercised through its actual window: duplicate
emails produced the second-save constraint error, both edited tabs retained
their values, and an independent SQLite read returned both original rows.
Correcting Personal's email and retrying saved both edited names and reflected
the normalized email back into the UI. The app remains open with those saved
demo values for further experimentation.

The checked-in Cargo lock pins the combined
GPUI Kit 0.13.0 / SeaORM 2.0.4 dependency graph used by this spike.

## Bounds of the spike

One reusable component type and one schema model; string/boolean editable fields;
fixed positive integer record IDs; every model field exposed; one tab per record
in declaration order; and every record submitted exactly once. The example has
two profiles but the generated form and save loop handle the declared count.
This is not general ActiveRecord expression lowering inside GPUI callbacks.

No new-record creation, arbitrary parent/child methods, field-level validation
DSL, optimistic locking, partial field projections, or association editing yet.
Other threads may continue extending the SeaORM/model API independently. The
next integration step is to make the worker/typed-value boundary reusable while
preserving both component-owned forms and parent-owned drafts.
