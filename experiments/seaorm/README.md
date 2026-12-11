# SeaORM application-schema experiment

**Question:** Can independent application schemas use one generic installed
SeaORM adapter? **Status:** In-progress checkpoint. The primary CLI currently
contains an unfinished edit, so the clean-room verifier needs a fresh run
after that work resumes. **Reproduce:** Use the isolated verifier below.
**Limits:** The CLIs are demonstration harnesses with bounded schema and result
semantics described in [the study](STUDY.md).

These are two independent application schemas for the generic `rustyruby-seaorm` adapter. `schema_app` declares `users(id, name, active)`; `ledger_schema_app` declares `entries(entry_key, code, points, done)` and `markers(id, label, enabled)`. Each app gem owns its JSON schema, feature manifest, and binding. Neither app passes `--plugin` or uses a custom program entry.

From the repository root, run the clean-room verifier with Ruby 3.4 and the installed Rust 1.94 toolchain:

```sh
RUSTUP_TOOLCHAIN=1.94.0 CARGO_NET_OFFLINE=true /Users/fkchang/.rvm/wrappers/ruby-3.4.10/ruby experiments/seaorm/verify.rb
```

It builds and installs the compiler, generic adapter, and both schema gems into a fresh isolated `GEM_HOME`/`GEM_PATH`; copies each app outside this checkout; checks the committed `Gemfile.lock` with frozen Bundler and builds against the committed `rustyruby-locks` Cargo graph; runs native CLIs in separate processes against disposable SQLite files; independently checks rows with Python's SQLite driver; verifies compiler errors; and runs the package-runtime cancellation test. The Cargo locks pin transitive SQLx, SQLite, and other crates in addition to the direct SeaORM/Tokio versions. It prints and preserves its artifact path; set `RUSTYRUBY_SEAORM_ARTIFACT_DIR` to choose its parent directory. It does not contact a production database or require Warp/Loco.

To adapt the example, copy `schema_app` as your application gem, change its `rustyruby/schema.json` table and columns, choose your feature name in `rustyruby/features.json`, and keep its binding and entry source pointed at that schema and `sea_orm::Store`. Add the app gem and `rustyruby-seaorm` to your program's Gemfile, install them, then `require` your feature and build with the installed compiler. Commit the resulting app `Gemfile.lock` and `rustyruby-locks/*.lock` to retain the tested dependency graph. The [experiment guide](../../experiments/seaorm/STUDY.md) lists the supported field types and exact outcome behavior.

The primary app's `cli.rb` demonstrates `init`, `create`, `read`, `optional`, `optional_id`, `query`, `list`, `bounds`, `query_active`, `update`, `tx_update`, `tx_update_rollback`, `commit`, `rollback`, `ignored_error`, `pool_escape`, `lazy`, `snapshot`, `save_snapshot`, `propagate`, and `nested_helper`. `order_eval`, `order_eval_swapped`, and `reuse_relation` are compiler evaluation-order probes. `list` prints every ordered row within its limit through checked `fetch(index)`; `bounds` reports errors for negative and past-end indexes. The first argument is the command and the second is a disposable SQLite URL such as `sqlite:///tmp/example.sqlite?mode=rwc`; later arguments are command values. Run `init` once per new database. The ledger app demonstrates the same adapter with different table and field names.

These CLIs are **demonstration harnesses**: handled operation failures print an `error_kind` (and sometimes `error_message`) to stdout and exit with status 0. They do not define a production process exit convention. `Store.run` and transaction operations still return explicit outcomes for an application to inspect and map to its desired exit status. See [the experiment guide](../../experiments/seaorm/STUDY.md) for exact result, save snapshot, transaction, and cancellation limits.
