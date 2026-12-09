# ruby2rust-seaorm

Experimental static schema adapter for standalone SQLite programs compiled by ruby2rust. The [contacts example](../../examples/sqlite/README.md) uses only this installed gem and a static `schema.rb` beside its Gemfile. The adapter parses the declarations without evaluating application code, then generates SeaORM 2.0.4 entities, typed relations, row wrappers, outcomes, and native bindings. Tokio 1.54.1 runs on the current thread. No Warp or Loco dependency is used.

The earlier application-schema-gem path remains available for reusable schema features. In that path, an application gem owns a JSON schema and feature manifest; see the experiment guide below.

See [the experiment guide](../../experiments/seaorm/STUDY.md) and [the example guide](../../experiments/seaorm/README.md). Run `/Users/fkchang/.rvm/wrappers/ruby-3.4.10/ruby spec/verify_seaorm_experiment.rb` from the repository to build and install all gems in an isolated temporary `GEM_HOME`, copy the apps outside the checkout, compile native CLIs, and verify SQLite persistence.

The API and runtime contract are provisional for this experiment. `install_schema` is an init-once bootstrap: an existing declared table returns a `schema` error without changing existing rows. It is not migration, reflection, or schema reconciliation. Only non-null integer, string, and boolean fields, one generated integer primary key, and unique fields are supported.

The adapter runs at compile time and emits a standalone Rust program. Async/result permissions apply only inside `Store.run` and transaction bodies; synchronous native callbacks do not inherit them.

Transaction drop after an insert is tested through the generated package lease and relation path, followed by a pool query and reopen. The native harness mirrors the generated transaction wrapper setup; it does not cancel an emitted Ruby transaction expression. Cancellation during commit and forced process death remain unresolved. This adapter's `Rc` scope handles are non-Send and stay on its current-thread runtime.
