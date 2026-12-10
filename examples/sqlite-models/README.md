# Callable SQLite models

With Ruby 3.4+ and Rust 1.94+, install both gems in the same Ruby gem environment.
Until these gems are published, run these commands from the repository root:

```sh
gem build ruby2rust.gemspec
(cd packages/ruby2rust-seaorm && gem build ruby2rust-seaorm.gemspec)
gem install --local ruby2rust-0.0.1.gem packages/ruby2rust-seaorm/ruby2rust-seaorm-0.1.0.gem
```

The [installation guide](../../docs/installed-workflow.md) covers compiler setup
and toolchain checks. With both gems installed, run:

```sh
cd examples/sqlite-models
bundle install
ruby2rust build contacts.rb --out contacts
./contacts init
./contacts create
./contacts update
./contacts async
./contacts find
```

`create` prints `1`, `ada@example.org`, and `Analytical Engines`. `update` prints
`ada.new@example.org`. `async` prints `ada.async@example.org` and `1`. The final
`find` reads `ada.async@example.org` in a new process. Run `init` once against a
new database; startup never creates or migrates tables automatically.

To author a separate application, make a directory containing this Gemfile,
run `bundle install`, add `schema.rb` and `config/database.yml`, and begin your
entry script with `require "ruby2rust/sqlite"`. Compile with
`ruby2rust build app.rb --out app` and deploy that binary with runtime config.

```ruby
# Gemfile
source "https://rubygems.org"
gem "ruby2rust", "= 0.0.1"
gem "ruby2rust-seaorm", "= 0.1.0"
```

The complete schema for this example is:

```ruby
class Company
  table :companies
  integer :id, primary_key: true
  string :name
  has_many :contacts
end

class Contact
  table :contacts
  integer :id, primary_key: true
  integer :company_id
  string :name
  string :email, unique: true
  belongs_to :company
  before_save :normalize_email

  def normalize_email
    self.email = email.strip.downcase
  end
end
```

For that standalone directory, create `config/database.yml`:

```yaml
development:
  adapter: sqlite3
  database: contacts.sqlite
  pool: 3
```

Save this complete entry as `app.rb`. The explicit `init` branch provisions the
tables from `schema.rb`; run it once before creating any records.

```ruby
require "ruby2rust/sqlite"

command = ARGV.fetch(0, "")
if command == "init"
  Database.install_schema
  puts "initialized"
elsif command == "create"
  Database.transaction do
    company = Company.create(name: "Analytical Engines")
    contact = Contact.create(company_id: company.id, name: "Ada", email: " ADA@example.org ")
    puts contact.id
    puts contact.email
    puts contact.company.name
  end
elsif command == "update"
  contact = Contact.find(1)
  contact.email = " ADA.NEW@example.org "
  contact.save
  puts contact.email
elsif command == "async"
  await do
    contact = Contact.find(1)
    contact.email = " ADA.ASYNC@example.org "
    contact.save
    company = contact.company
    puts contact.email
    puts company.contacts.where(name: "Ada").to_a.length
  end
elsif command == "find"
  contact = Contact.find(1)
  puts contact.email
else
  abort("commands: init, create, update, async, find")
end
```

Then run from your new application directory:

```sh
bundle install
ruby2rust build app.rb --out app
./app init
./app create
./app update
./app async
./app find
```

`schema.rb` declares callable model constants, required typed fields, a required
`belongs_to` foreign key, and its inverse `has_many`. It is parsed statically;
it is never loaded as executable Ruby. Model operations need no Rust code,
connection argument, `.await`, or `.value!`.

```ruby
contact = Contact.create(company_id: company.id, name: "Ada", email: " ADA@example.org ")
contact.email = " ADA.NEW@example.org "
contact.save
puts contact.email
```

Successful `save` returns true, updates that receiver, and clears dirty fields.
Every create and save runs `before_save` once, including a save with no changes.
The hook may make a clean record dirty. Source callback methods currently support
field assignments, literals, same-type integer/string addition, and string
`strip`, `downcase`, and `upcase`. They cannot call database operations, other
helpers, or recursive save. Unsupported callbacks fail at compilation.

`await do` infers waiting only for registered model database operations. Setters
and relation builders remain synchronous. It executes sequentially on the same
current-thread runtime and connection context. Ordinary helper methods and
ordinary synchronous callbacks do not inherit these capabilities.

`Database.transaction do ... end` makes model calls and association lookups use
the transaction, including uncommitted rows. A backend failure stops the block
and rolls it back. Records previously bound to the pool cannot be used to escape
the transaction. Nested transactions and database overrides inside an async or
transaction scope are rejected. Records and relations created within a scope
must stay within that scope.

Configuration is read when the executable runs, not when it is compiled:

- `DATABASE_URL` overrides file configuration.
- `RUBY2RUST_DATABASE_CONFIG` selects a file; otherwise use `config/database.yml`
  relative to the process working directory.
- Select the environment with `RUBY2RUST_ENV`, then `RACK_ENV`, then `development`.
- The supported YAML subset is an environment mapping with two-space-indented
  scalar `adapter: sqlite3`, `database: path`, optional positive `pool:` (default 1), or `url:`.
  Single/double quotes are accepted only around plain values; backslash escapes and embedded matching quotes (including YAML doubled quotes) are rejected. Relative database
  paths resolve from the working directory. ERB, tags, anchors, nested mappings,
  aliases, duplicate keys/sections, and arbitrary Ruby are rejected.

To run from another directory, set the config override to an absolute path and
use an absolute database path or `DATABASE_URL`. Deploy the binary and its runtime
configuration; the original checkout is not needed. File-backed SQLite accepts a configurable maximum connection count. In-memory
SQLite requires `pool: 1`. With `DATABASE_URL`, use `DATABASE_POOL` (default 1).
The adapter uses a current-thread non-Send runtime. Named pools,
general threaded async execution, and arbitrary helper async inference are not
implemented.

An explicit scoped connection needs no configuration file or default database:

```ruby
require "ruby2rust/sqlite"
Database.with(ARGV.fetch(0, "")) do |db|
  contact = Contact.find(1)
  puts contact.email
end
```

The block parameter reserves the scope; model calls select that connection
implicitly. This explicit scope cannot be nested in an await/transaction block.

Strict `find`, configuration errors, and backend failures stop the model execution
and exit nonzero with a diagnostic. This is not Ruby rescue/raise or validation
false behavior. Nullable `find_by`, validations, callback abort, association caching,
autosave, migrations, and deletion are not exposed by this model API. Model local
assignment follows the compiler's ownership rules; Ruby reference-alias semantics
are not promised. The older explicit [Store API](../sqlite/README.md) remains
available separately.

Run `ruby spec/verify_sqlite_models.rb` from the repository root with Ruby 3.4+ for
installed-gem, independent SQLite, configuration, hook, association, transaction,
and scoped-runtime acceptance checks.
