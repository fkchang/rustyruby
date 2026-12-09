# SQLite contacts

This application uses the installed `ruby2rust` compiler and `ruby2rust-seaorm` adapter. Its `schema.rb` declares the typed `Contact` schema with integer, string, and boolean fields. The adapter reads this file as static declarations during compilation; it does not execute the file. The compiler finds `schema.rb` beside the application's `Gemfile`, regardless of the current working directory. A missing file or unsupported Ruby in it stops the build with a location or path diagnostic.

With Ruby 3.4+ and Rust 1.94+, install the `ruby2rust` and `ruby2rust-seaorm` gems in the same gem environment. Until these gems are published, build their archives from the checkout root:

```sh
gem build ruby2rust.gemspec
(cd packages/ruby2rust-seaorm && gem build ruby2rust-seaorm.gemspec)
gem install --local ruby2rust-0.0.1.gem packages/ruby2rust-seaorm/ruby2rust-seaorm-0.1.0.gem
```

Copy `examples/sqlite` wherever you want; the app does not use checkout paths. Enter the copied directory and run:

```sh
bundle check
ruby2rust build contacts.rb --out contacts
DB="sqlite://$(pwd)/contacts.sqlite?mode=rwc"
./contacts init "$DB"                 # once for a new SQLite file
./contacts create "$DB" Ada ada@example.org
./contacts find "$DB" 1
./contacts filter "$DB" Ada
./contacts update "$DB" 1 ada.new@example.org
./contacts list "$DB"
./contacts find "$DB" 999              # not_found
./contacts rollback "$DB" Temporary temp@example.org # rolled_back
./contacts filter "$DB" Temporary      # 0
./contacts create "$DB" Duplicate ada.new@example.org # constraint
```

The database file persists across invocations. `init` is an initial bootstrap, not a migration: running it again reports `schema` and exits with status 1. A missing strict `find`, a uniqueness failure, and other database errors also exit with status 1 after `Store.run` closes. An empty `filter` prints `0`; the deliberate `rollback` prints `rolled_back` and exits successfully. `Store.run` opens and closes a scoped connection, and `.await` executes each operation. A `Contact` row is available through `db.contacts` or `tx.contacts`; it does not hold a global connection. The schema supports non-null integer, string, and boolean fields, exactly one integer primary key, and optional unique fields. Keep `Gemfile.lock` and the generated `ruby2rust-locks/*.lock` when distributing an application build.

The application owns only these Ruby files and its lockfiles. The adapter owns the native binding and generated Rust. No application schema gem, feature manifest, or hand-written Rust is needed.

## Write your own script

In a new directory, use this `Gemfile`:

```ruby
source "https://rubygems.org"
gem "ruby2rust", "= 0.0.1"
gem "ruby2rust-seaorm", "= 0.1.0"
```

Put this `schema.rb` beside it:

```ruby
class Note
  table :notes
  integer :id, primary_key: true
  string :title, unique: true
  boolean :done
end
```

Then write `notes.rb` without loading the schema file yourself:

```ruby
require "ruby2rust/sqlite"

url = ARGV.fetch(0, "")
result = Store.run(url) do |db|
  db.install_schema.await.value! # only for a new database
  note = db.notes.create(title: "First", done: false).await.value!
  puts db.notes.find(note.id).await.value!.title
end
unless result.ok?
  warn result.error_kind
  exit(1)
end
```

Run `bundle check`, `ruby2rust build notes.rb --out notes`, then `./notes "sqlite://$(pwd)/notes.sqlite?mode=rwc"`. `db.notes` is generated from `table :notes`, and `create` takes every declared field except the primary key. Use `db.notes.where(title: "First").to_a.await` for a list. The schema reader accepts only literal class, table, field, and boolean flag declarations; it rejects executable Ruby.

The earlier [schema-gem experiment](../../experiments/seaorm/STUDY.md) remains available for reusable packaged schemas and describes the adapter's bounded outcome and transaction semantics.
