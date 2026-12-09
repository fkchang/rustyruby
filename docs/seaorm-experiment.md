# Standalone SeaORM experiment

Status: **provisional experiment**, built December 2026 on `experiment/standalone-seaorm`. These choices do not settle ruby2rust's general async, exception, or concurrency language design. The experiment keeps the existing Warp/Loco paths separate and makes no inference about `concurrently` or `parallel_map`.

## Architecture

An application gem declares a static JSON schema and a ruby2rust feature. The generic `ruby2rust-seaorm` gem validates the schema and generates SeaORM entities, ActiveModels, typed connection-bound relations, rows, outcomes, and native operations. The compiler receives only generic native surface metadata: Cargo crate alias/features, typed keywords, scoped block/result types, and required/exclusive capabilities. No table or model name is embedded in the compiler or generic adapter runtime.

`Store.run(url) { |db| ... }` owns one current-thread Tokio runtime and one SQLite pool for the duration of the block. It closes the pool on success and on a checked-value error. A separate invocation reopens persisted rows. There is no global database handle. The pinned Cargo dependencies are `sea_orm` aliasing package `sea-orm` `=2.0.4` with `sqlx-sqlite`, `runtime-tokio`, and `macros`, with default features disabled, and Tokio `=1.54.1` with `macros` and `rt`. Build with `RUSTUP_TOOLCHAIN=1.94.0`; the machine's default toolchain is unchanged. The emitted crate retains `#![forbid(unsafe_code)]`.

The app example's source uses the schema feature directly:

```ruby
require "example/database"

result = Store.run(url) do |db|
  created = db.users.create(name: "Ada", active: true).await
  if created.ok?
    user = created.value!
    user.name = "Ada Lovelace"
    saved = user.save.await
    puts saved.value!.name if saved.ok?
  else
    puts created.error_message
  end
end
puts result.error_kind unless result.ok?
```

The app also provides `db.install_schema.await` for an **init-once bootstrap**. It creates all declared tables in one SQLite transaction. If any table already exists, it returns a `schema` error, rolls back any earlier table creations in that bootstrap, and preserves existing rows. It does not compare an existing table with the schema, migrate it, or make repeated init calls idempotent. SQL identifiers are validated; generated DDL quotes them. Schema table names that collide with database operations, record field names that collide with `save`, and Rust reserved words are rejected during schema loading.

## Add an application schema

Create an application gem using the [example schema gem](../examples/seaorm/schema_app) as a template. Put a declarative `ruby2rust/schema.json` in that gem with a `tables` array. Each table has a lowercase identifier `name` and `columns`; each column has `name` and `type` (`integer`, `string`, or `boolean`). Mark exactly one integer column `primary_key: true` and optionally mark fields `unique: true`. The primary key can have an app-chosen name, as `entry_key` does in the ledger schema. All columns are non-null. Unknown schema/table/column keys and non-boolean flags are rejected, so deferred options such as `nullable` or `default` cannot be silently accepted. The schema belongs to the application, not to the compiler or generic adapter.

Here is a complete independent `books-schema` gem. Place these files under a new `books_schema/` directory:

```text
books_schema/
  books_schema.gemspec
  ruby2rust/
    schema.json
    features.json
    database_entry.rb
    bindings/database.rb
```

`books_schema.gemspec`:

```ruby
Gem::Specification.new do |spec|
  spec.name = "books-schema"
  spec.version = "0.1.0"
  spec.summary = "Typed books database for ruby2rust"
  spec.authors = ["Application contributors"]
  spec.required_ruby_version = ">= 3.4"
  spec.files = Dir["ruby2rust/**/*"].select { |path| File.file?(path) }
  spec.metadata["ruby2rust.features"] = "ruby2rust/features.json"
  spec.add_dependency "ruby2rust-seaorm", "= 0.1.0"
end
```

`ruby2rust/schema.json`:

```json
{
  "tables": [{
    "name": "books",
    "columns": [
      {"name": "book_key", "type": "integer", "primary_key": true},
      {"name": "title", "type": "string", "unique": true},
      {"name": "pages", "type": "integer"},
      {"name": "published", "type": "boolean"}
    ]
  }]
}
```

`ruby2rust/features.json` (paths are relative to the schema gem root):

```json
{
  "features": {
    "books/database": {
      "source": "ruby2rust/database_entry.rb",
      "binding": "ruby2rust/bindings/database.rb"
    }
  }
}
```

`ruby2rust/bindings/database.rb`:

```ruby
require "ruby2rust/seaorm"
Ruby2Rust::SeaORM.register(self, File.expand_path("../schema.json", __dir__))
```

`ruby2rust/database_entry.rb`:

```ruby
rust_import "sea_orm::Store", as: :Store
```

Create a separate `app/` directory with this `Gemfile` and these three entry scripts. The feature name in `require` must match `features.json`:

```ruby
# Gemfile
source "https://rubygems.org"
gem "ruby2rust", "= 0.0.1"
gem "ruby2rust-seaorm", "= 0.1.0"
gem "books-schema", "= 0.1.0"
```

```ruby
# init.rb
require "books/database"
url = ARGV.fetch(0, "")
result = Store.run(url) do |db|
  puts db.install_schema.await.error_kind
end
puts result.error_kind unless result.ok?
```

```ruby
# create.rb
require "books/database"
url = ARGV.fetch(0, "")
result = Store.run(url) do |db|
  created = db.books.create(title: "Independent", pages: 220, published: true).await
  if created.ok?
    puts created.value!.book_key
  else
    puts created.error_kind
  end
end
puts result.error_kind unless result.ok?
```

```ruby
# read.rb
require "books/database"
url = ARGV.fetch(0, "")
result = Store.run(url) do |db|
  found = db.books.find(1).await
  if found.ok?
    puts found.value!.title
  else
    puts found.error_kind
  end
end
puts result.error_kind unless result.ok?
```

With those files under `/tmp/ruby2rust-seaorm-guide-books/books_schema` and `/tmp/ruby2rust-seaorm-guide-books/app`, these commands build from local compiler and adapter gems and run outside the checkout:

```sh
R2R_ROOT=/tmp/ruby2rust-seaorm-worktree
R2R_WORK=/tmp/ruby2rust-seaorm-guide-books
R2R_RUBY=/Users/fkchang/.rvm/rubies/ruby-3.4.10/bin/ruby
R2R_GEMS="$R2R_WORK/gems"
mkdir -p "$R2R_GEMS"
export GEM_HOME="$R2R_GEMS" GEM_PATH="$R2R_GEMS"
export RUSTUP_TOOLCHAIN=1.94.0 CARGO_NET_OFFLINE=true
unset RUBYLIB RUBYOPT BUNDLE_GEMFILE
(cd "$R2R_ROOT" && "$R2R_RUBY" -S gem build ruby2rust.gemspec --output "$R2R_WORK/ruby2rust-0.0.1.gem")
(cd "$R2R_ROOT/packages/ruby2rust-seaorm" && "$R2R_RUBY" -S gem build ruby2rust-seaorm.gemspec --output "$R2R_WORK/ruby2rust-seaorm-0.1.0.gem")
(cd "$R2R_WORK/books_schema" && "$R2R_RUBY" -S gem build books_schema.gemspec --output "$R2R_WORK/books-schema-0.1.0.gem")
"$R2R_RUBY" -S gem install --local --bindir "$R2R_GEMS/bin" --ignore-dependencies --no-document "$R2R_WORK/ruby2rust-0.0.1.gem" "$R2R_WORK/ruby2rust-seaorm-0.1.0.gem" "$R2R_WORK/books-schema-0.1.0.gem"
cd "$R2R_WORK/app"
"$R2R_RUBY" -S bundle lock --local
"$R2R_RUBY" -S bundle check
"$R2R_RUBY" "$R2R_GEMS/bin/ruby2rust" build init.rb --out init
"$R2R_RUBY" "$R2R_GEMS/bin/ruby2rust" build create.rb --out create
"$R2R_RUBY" "$R2R_GEMS/bin/ruby2rust" build read.rb --out read
R2R_DB_URL="sqlite://$R2R_WORK/books.sqlite?mode=rwc"
./init "$R2R_DB_URL"
./create "$R2R_DB_URL"
./read "$R2R_DB_URL"
```

The first `bundle lock --local` creates `app/Gemfile.lock`; the first successful `ruby2rust build` creates `app/ruby2rust-locks/<graph>.lock`. Later builds use that Cargo lock with `--locked`. Commit both lockfiles to retain the tested transitive graph. The example uses a disposable file and `init` runs once. This experiment supports **one schema feature per compiled program**, because each feature registers `sea_orm::Store`; a single schema feature can declare multiple tables. No `--plugin`, app-specific compiler branch, or custom program entry is needed.

## Provisional API and exact outcomes

`db.users` and `tx.users` return relations bound to their original connection. `create(name: ..., active: ...)`, `find(id)`, `find_by(name: ...)`, `where(name: ...)`, `order("name", "asc")`, `limit(n)`, and `to_a` use typed schema fields. `where` can combine multiple equality fields; order accepts a validated column and `asc` or `desc`; invalid order or negative limit produces an `invalid_query` outcome when executed. Query filter values go through SeaORM expressions and bound parameters. Relation construction, sorting/limit selection, and future construction perform no database I/O. `.await` is the execution boundary.

| Awaited outcome | `ok?` | `found?` | `not_found?` | `backend_error?` | `error_kind` |
| --- | --- | --- | --- | --- | --- |
| `create`, `save`, or strict `find` with a row | true | true | false | false | `none` |
| `find_by` with no row | true | false | false | false | `none` |
| Strict `find` with no row | false | false | true | false | `not_found` |
| Unique, open, schema, or other database failure | false | false | false | true | `constraint`, `open`, `schema`, or `backend` |
| Transaction/scope rejection | false | false | false | false | `rolled_back`, `rollback_only`, `pool_escape`, `nested_transaction`, or `nested_runtime` |
| List `fetch(index)` outside `0...length` | false | false | false | false | `index_out_of_bounds` |

`error_message` is an empty string on success and a message on failure. `found?` reports a present row; it is false for successful unit and list outcomes. `to_a.await.value!` is an opaque list wrapper with `length`, `first`, and synchronous `fetch(index)`. `fetch` returns an explicit row outcome for any index, with `index_out_of_bounds` for a negative or past-end index; it clones the selected row. `first` returns a successful missing outcome for an empty list. `find_by` absence is a successful missing outcome, **not Ruby `nil`**. `value!` on either successful absence propagates `not_found`.

`value!` checks and clones a successful value, then uses Rust `?` to propagate an error to the nearest database Result scope. The compiler accepts it inside `Store.run` or transaction blocks and rejects it outside those scopes. This is not general Ruby `rescue` or an implicit await. Unchecked access is explicit: a missing or failed outcome must be inspected or checked; no create/save failure is silently unwrapped. `Store.run` and `db.transaction { |tx| ... }.await` themselves return unit outcomes, so callers can inspect their errors. A manually ignored outcome outside a transaction remains the caller's decision.

Native yielding blocks start with only the capabilities their binding explicitly declares. A synchronous UI or callback block inside `Store.run` does **not** inherit permission to use `.await` or `value!`; the compiler rejects those calls there. Ordinary synchronous helpers likewise do not inherit permissions from the call site. No async callback inference is part of this experiment.

Record getters return typed scalar copies. Setters change an owned in-memory row and mark only those fields dirty. `user.save` clones the row **at future construction**; `.await` updates only dirty fields and returns an outcome whose successful value is a clean updated row. The original row remains usable, with its own dirty state and possibly stale values; it is not silently moved or refreshed. A save with no dirty fields succeeds without a write. The row, relation, and list wrappers are local to the Store or transaction scope; opaque values cannot pass through ordinary Ruby helper signatures in this experiment. `create`, `where`, and `find_by` snapshot owned scalar inputs when the future/relation is constructed; relation chaining clones query metadata and filter values. Typed keyword calls evaluate the receiver, then positional arguments, then keyword expressions in source order before schema-order lowering; borrowed relation receivers stay reusable. `value!` and `save` clone row data as stated; connection handles are shared within the scope.

## Transactions and cancellation

`db.transaction do |tx| ... end.await` begins a SeaORM transaction and commits only after a clean body. `tx.users` and rows read through it keep the transaction connection for `create`, query, and `save`; there is no pool fallback. Every executed transaction-bound DB failure marks the transaction rollback-only, even if the Ruby block ignores its outcome. `tx.request_rollback(reason)` marks a deferred rollback and rejects later transaction work with `rollback_only`. A prebuilt pool relation/future awaited inside the transaction fails with `pool_escape` before I/O and marks the transaction rollback-only. Nested transactions are rejected rather than using SeaORM savepoints. An RAII lease clears active transaction state on normal return or future drop, including cancellation; pool teardown remains possible afterward.

The native test aborts a current-thread local task after a package transaction relation inserts, before commit. It mirrors the emitted wrapper's lease acquisition, verifies the lease clears on drop, then uses the package pool relation to confirm the row is absent, closes the pool, and reopens the database to confirm absence. It does not cancel an emitted Ruby transaction expression. Cancellation during commit, rollback error after cancellation, and forced process death are not established. This adapter uses `Rc` in its scope context and is **non-Send**: its scoped handles cannot transfer across threads. General language `Send`/`Sync` and concurrency design remains open. No source-language cancellation construct is selected here.

## Reproduce and limits

Run `RUSTUP_TOOLCHAIN=1.94.0 CARGO_NET_OFFLINE=true /Users/fkchang/.rvm/wrappers/ruby-3.4.10/ruby spec/verify_seaorm_experiment.rb`. The verifier builds and installs the compiler, adapter, and two app-owned schema gems in a fresh isolated `GEM_HOME`/`GEM_PATH`; clears inherited Ruby source and bundle injection; copies both app sources outside the checkout; checks the committed Gemfile/Cargo locks; compiles native CLIs using the installed compiler and feature manifests; invokes commands in separate processes; checks rows independently with Python's SQLite driver; checks compiler diagnostics; and runs the native drop test. It prints and **preserves** its artifact directory. Set `RUBY2RUST_SEAORM_ARTIFACT_DIR=/tmp/my-seaorm-artifacts` to choose the parent directory for a fresh run. The schemas are `users(id, name, active)` and the independent ledger `entries(entry_key, code, points, done)` plus `markers(id, label, enabled)`.

The example CLIs are demonstration harnesses. A handled operation failure prints its kind to stdout and exits with status 0; this is not a process exit convention for real applications. The returned outcomes let a caller choose an exit status after inspecting the result. The [example guide](../examples/seaorm/README.md) maps the commands.

The implemented scope excludes nullable fields, associations, deletion, callbacks, general migrations, query expressions beyond equality, and ordinary Ruby array/nil conversion of opaque database wrappers. Package-specific source generation is compile-time Ruby inside the app feature binding; the output program has no runtime Ruby dependency. Measurements below count source and generated Rust separately, since a short application call site does not reflect adapter cost.

| Layer | Lines (including blank/comment lines) |
| --- | ---: |
| Compiler/binding generic diff | 128 added, 36 removed (92 net) |
| Generic adapter Ruby | 544 |
| Shared Rust runtime template | 223 |
| Both application schemas and feature bindings | 55 |
| Primary example CLI source | 234 |
| Independent ledger CLI source | 31 |
| Generated standalone Rust, one-table CLI | 1032 |

The generated Rust count includes the shared Rust runtime template, generated entity/relation code, and emitted application code. These rows overlap and should not be summed as a total implementation size. Dependency lockfiles are excluded from source-line counts.
