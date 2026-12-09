require "fileutils"
require "json"
require "open3"
require "rbconfig"
require "tmpdir"

ROOT = File.expand_path("../..", __dir__)
RUBY = RbConfig.ruby

def command(env, *argv, chdir: nil)
  options = chdir ? {chdir: chdir} : {}
  output, error, status = Open3.capture3(env, *argv, **options)
  [output, error, status]
end

def checked(env, *argv, chdir: nil)
  output, error, status = command(env, *argv, chdir: chdir)
  raise "#{argv.join(' ')} failed (#{status.exitstatus}): #{error}" unless status.success?
  output
end

def expect(actual, expected, label)
  raise "#{label}: expected #{expected.inspect}, got #{actual.inspect}" unless actual == expected
end

def reject_schema(table, expected)
  Ruby2Rust::SeaORM::Schema.new("tables" => [table])
  raise "schema accepted #{expected}"
rescue ArgumentError => error
  raise "wrong schema diagnostic: #{error.message}" unless error.message.include?(expected)
end

artifact_base = ENV.fetch("RUBY2RUST_SEAORM_ARTIFACT_DIR", "/tmp/ruby2rust-seaorm/artifacts")
FileUtils.mkdir_p(artifact_base)
directory = Dir.mktmpdir("verify-", artifact_base)
warn "SeaORM verifier artifacts: #{directory}"
begin
  require File.join(ROOT, "packages/ruby2rust-seaorm/lib/ruby2rust/seaorm/schema")
  columns = [
    {"name" => "id", "type" => "integer", "primary_key" => true},
    {"name" => "name", "type" => "string"}
  ]
  reject_schema({"name" => "transaction", "columns" => columns}, "collides with a database operation")
  reject_schema({"name" => "items", "columns" => [columns.first, {"name" => "save", "type" => "string"}]}, "collides with a record operation")
  reject_schema({"name" => "items", "columns" => [columns.first, {"name" => "type", "type" => "string"}]}, "reserved Rust schema identifier")
  reject_schema({"name" => "items", "columns" => columns, "nullable" => true}, "table has unknown key nullable")
  reject_schema({"name" => "items", "columns" => [columns.first, columns.last.merge("default" => "x")]}, "column in items has unknown key default")
  reject_schema({"name" => "items", "columns" => [columns.first, columns.last.merge("unique" => "true")]}, "unique in items must be boolean")
  reject_schema({"name" => "items", "columns" => [columns.first.merge("primary_key" => 1), columns.last]}, "primary_key in items must be boolean")
  begin
    Ruby2Rust::SeaORM::Schema.new("tables" => [{"name" => "items", "columns" => columns}], "nullable" => true)
    raise "schema accepted unknown top-level key"
  rescue ArgumentError => error
    raise "wrong schema diagnostic: #{error.message}" unless error.message.include?("schema has unknown key nullable")
  end

  home = File.join(directory, "gems")
  environment = {
    "GEM_HOME" => home,
    "GEM_PATH" => home,
    "RUBYLIB" => nil,
    "RUBYOPT" => nil,
    "RUBYGEMS_GEMDEPS" => nil,
    "BUNDLE_GEMFILE" => nil,
    "BUNDLE_PATH" => nil,
    "RUSTUP_TOOLCHAIN" => "1.94.0",
    "CARGO_NET_OFFLINE" => "true"
  }
  packages = [
    [ROOT, "ruby2rust.gemspec", "ruby2rust-0.0.1.gem"],
    [File.join(ROOT, "packages/ruby2rust-seaorm"), "ruby2rust-seaorm.gemspec", "ruby2rust-seaorm-0.1.0.gem"],
    [File.join(ROOT, "experiments/seaorm/schema_app"), "schema_app.gemspec", "ruby2rust-seaorm-example-0.1.0.gem"],
    [File.join(ROOT, "experiments/seaorm/ledger_schema_app"), "ledger_schema_app.gemspec", "ruby2rust-seaorm-ledger-0.1.0.gem"]
  ]
  archives = packages.map do |path, spec, name|
    archive = File.join(directory, name)
    checked(environment, RUBY, "-S", "gem", "build", spec, "--output", archive, chdir: path)
    archive
  end
  checked(environment, RUBY, "-S", "gem", "install", "--local", "--bindir", File.join(home, "bin"),
    "--ignore-dependencies", "--no-document", *archives)
  compiler = File.join(home, "bin/ruby2rust")

  app = File.join(directory, "app")
  FileUtils.cp_r(File.join(ROOT, "experiments/seaorm/app"), app)
  app_env = environment.merge("BUNDLE_GEMFILE" => File.join(app, "Gemfile"), "BUNDLE_FROZEN" => "true")
  checked(app_env, RUBY, "-S", "bundle", "check", chdir: app)
  app_lock = File.join(app, "Gemfile.lock")
  expect(File.binread(app_lock), File.binread(File.join(ROOT, "experiments/seaorm/app/Gemfile.lock")), "primary bundle lock retained")
  app_cargo_lock = Dir[File.join(app, "ruby2rust-locks/*.lock")].fetch(0)
  raise "missing primary Cargo lock" unless File.file?(app_cargo_lock)
  binary = File.join(app, "seaorm-cli")
  checked(app_env, RUBY, compiler, "build", File.join(app, "cli.rb"), "--out", binary, chdir: app)
  expect(File.binread(app_cargo_lock), File.binread(File.join(ROOT, "experiments/seaorm/app/ruby2rust-locks", File.basename(app_cargo_lock))), "primary Cargo lock retained")
  url = "sqlite://#{directory}/users.sqlite?mode=rwc"
  run = ->(*args) { checked(app_env, binary, *args, chdir: app) }

  expect(run.call("init", url), "none\n", "schema install")
  expect(run.call("create", url, "Ada"), "1\n", "create")
  expect(run.call("init", url), "schema\n", "repeat bootstrap rejects existing table")
  expect(run.call("read", url, "1"), "Ada\n", "reopen and find")
  expect(run.call("query", url, "Ada"), "1\nAda\n", "filter")
  expect(run.call("query", url, "Ada' OR 1=1 --"), "0\n", "parameterized filter")
  expect(run.call("optional", url, "absent"), "true\nfalse\nnone\n", "optional absence")
  expect(run.call("optional_id", url, "999"), "true\nfalse\nnone\n", "optional id absence")
  expect(run.call("read", url, "999"), "not_found\n", "strict absence")
  expect(run.call("update", url, "1", "Grace"), "Grace\n", "dirty save")
  expect(run.call("read", url, "1"), "Grace\n", "saved row persists")
  expect(run.call("create", url, "Grace").lines.first, "constraint\n", "unique constraint")
  expect(run.call("commit", url, "Committed"), "none\nnone\n", "transaction commit")
  expect(run.call("rollback", url, "RolledBack", "AfterRequest"), "rollback_only\nrolled_back\n", "requested rollback")
  expect(run.call("ignored_error", url, "Failed", "Later"), "constraint\nrollback_only\nrolled_back\n", "ignored transaction failure")
  expect(run.call("pool_escape", url, "PoolAttempt", "TxBeforeEscape"), "pool_escape\nrolled_back\n", "pool escape")
  expect(run.call("lazy", url, "LazyNever"), "constructed\n", "lazy future")
  expect(run.call("snapshot", url, "Original", "Changed"), "none\n", "write input snapshot")
  expect(run.call("list", url, "1"), "1\nCommitted\n", "order and limit")
  expect(run.call("list", url, "2"), "2\nCommitted\nGrace\n", "ordered first two rows")
  expect(run.call("list", url, "3"), "3\nCommitted\nGrace\nOriginal\n", "all materialized rows")
  expect(run.call("bounds", url), "index_out_of_bounds\nindex_out_of_bounds\n", "negative and past-end list fetch")
  expect(run.call("query_active", url), "1\nOriginal\n", "boolean filter and descending order")
  expect(run.call("save_snapshot", url, "1", "FirstSave"), "FirstSave\nlater in memory\n", "save snapshot and copied row")
  expect(run.call("read", url, "1"), "FirstSave\n", "save snapshot persisted")
  expect(run.call("tx_update", url, "1", "TxUpdated"), "none\nnone\n", "transaction bound save")
  expect(run.call("read", url, "1"), "TxUpdated\n", "transaction save committed")
  expect(run.call("tx_update_rollback", url, "1", "UndoMe"), "rolled_back\n", "transaction save rollback")
  expect(run.call("read", url, "1"), "TxUpdated\n", "transaction update rolled back")
  expect(run.call("propagate", url, "TxUpdated"), "constraint\n", "checked propagation")
  expect(run.call("nested_helper", url), "nested_runtime\n", "runtime guard through sync helper")
  expect(run.call("read", url, "1"), "TxUpdated\n", "pool teardown after error")
  expect(run.call("query", "sqlite://#{directory}/missing-schema.sqlite?mode=rwc", "x"), "schema\n", "schema error")
  expect(run.call("read", "sqlite://#{directory}/missing-dir/bad.sqlite?mode=rwc", "1"), "open\n", "open error")

  inspected = checked(environment, "python3", "-c", <<~PYTHON, File.join(directory, "users.sqlite"))
    import json, sqlite3, sys
    db = sqlite3.connect(sys.argv[1])
    print(json.dumps(db.execute("select name, active from users order by id").fetchall()))
  PYTHON
  expect(JSON.parse(inspected), [["TxUpdated", 1], ["Committed", 1], ["Original", 1]], "independent SQLite inspection")

  eval_url = "sqlite://#{directory}/evaluation.sqlite?mode=rwc"
  expect(run.call("init", eval_url), "none\n", "evaluation schema install")
  expect(run.call("order_eval", eval_url, "EvalA"), "receiver\nactive\nname\nnone\n", "receiver then swapped keywords")
  expect(run.call("order_eval_swapped", eval_url, "EvalB"), "receiver\nname\nactive\nnone\n", "source keyword order")
  expect(run.call("reuse_relation", eval_url, "ReuseA", "ReuseB"), "none\nnone\nnone\n", "borrowed relation reused")
  inspected_eval = checked(environment, "python3", "-c", <<~PYTHON, File.join(directory, "evaluation.sqlite"))
    import json, sqlite3, sys
    db = sqlite3.connect(sys.argv[1])
    print(json.dumps(db.execute("select name, active from users order by id").fetchall()))
  PYTHON
  expect(JSON.parse(inspected_eval), [["EvalA", 1], ["EvalB", 1], ["ReuseA", 1], ["ReuseB", 0]], "keyword trace persisted rows")

  ledger = File.join(directory, "ledger-app")
  FileUtils.cp_r(File.join(ROOT, "experiments/seaorm/ledger_app"), ledger)
  ledger_env = environment.merge("BUNDLE_GEMFILE" => File.join(ledger, "Gemfile"), "BUNDLE_FROZEN" => "true")
  checked(ledger_env, RUBY, "-S", "bundle", "check", chdir: ledger)
  ledger_lock = File.join(ledger, "Gemfile.lock")
  expect(File.binread(ledger_lock), File.binread(File.join(ROOT, "experiments/seaorm/ledger_app/Gemfile.lock")), "ledger bundle lock retained")
  ledger_cargo_lock = Dir[File.join(ledger, "ruby2rust-locks/*.lock")].fetch(0)
  raise "missing ledger Cargo lock" unless File.file?(ledger_cargo_lock)
  ledger_binary = File.join(ledger, "ledger-cli")
  checked(ledger_env, RUBY, compiler, "build", File.join(ledger, "cli.rb"), "--out", ledger_binary, chdir: ledger)
  expect(File.binread(ledger_cargo_lock), File.binread(File.join(ROOT, "experiments/seaorm/ledger_app/ruby2rust-locks", File.basename(ledger_cargo_lock))), "ledger Cargo lock retained")
  ledger_url = "sqlite://#{directory}/ledger.sqlite?mode=rwc"
  expect(checked(ledger_env, ledger_binary, "init", ledger_url), "none\n", "second schema install")
  expect(checked(ledger_env, ledger_binary, "init", ledger_url), "schema\n", "second schema repeat install")
  expect(checked(ledger_env, ledger_binary, "create", ledger_url, "ledger-1"), "1\n", "second schema create")
  expect(checked(ledger_env, ledger_binary, "query", ledger_url), "1\nledger-1\n", "second schema query")
  inspected_ledger = checked(environment, "python3", "-c", <<~PYTHON, File.join(directory, "ledger.sqlite"))
    import json, sqlite3, sys
    db = sqlite3.connect(sys.argv[1])
    print(json.dumps(db.execute("select entry_key, code, points, done from entries").fetchall()))
  PYTHON
  expect(JSON.parse(inspected_ledger), [[1, "ledger-1", 7, 0]], "independent non-id primary key inspection")
  conflict_path = File.join(directory, "conflict.sqlite")
  checked(environment, "python3", "-c", <<~PYTHON, conflict_path)
    import sqlite3, sys
    db = sqlite3.connect(sys.argv[1])
    db.execute("create table markers (id integer primary key, legacy text not null)")
    db.execute("insert into markers (legacy) values ('kept')")
    db.commit()
  PYTHON
  conflict_url = "sqlite://#{conflict_path}?mode=rwc"
  expect(checked(ledger_env, ledger_binary, "init", conflict_url), "schema\n", "incompatible existing table")
  inspected_conflict = checked(environment, "python3", "-c", <<~PYTHON, conflict_path)
    import json, sqlite3, sys
    db = sqlite3.connect(sys.argv[1])
    tables = db.execute("select name from sqlite_master where type='table' and name in ('entries', 'markers') order by name").fetchall()
    rows = db.execute("select legacy from markers").fetchall()
    print(json.dumps([tables, rows]))
  PYTHON
  expect(JSON.parse(inspected_conflict), [[['markers']], [['kept']]], "atomic bootstrap preserves incompatible table")

  def negative(env, ruby, compiler, app, source, expected)
    path = File.join(app, "negative.rb")
    File.write(path, source)
    _output, error, status = command(env, ruby, compiler, "emit", path, chdir: app)
    raise "expected #{expected.inspect}, got #{error.inspect}" if status.success? || !error.include?(expected)
  end

  prelude = "require \"example/database\"\nStore.run(\"sqlite:///tmp/test.sqlite?mode=rwc\") do |db|\n"
  negative(app_env, RUBY, compiler, app, prelude + "  db.users.create(name: \"x\", active: true, surprise: 1).await\nend\n", "unknown keyword surprise")
  negative(app_env, RUBY, compiler, app, prelude + "  db.users.create(name: \"x\", name: \"y\", active: true).await\nend\n", "duplicate keyword name")
  negative(app_env, RUBY, compiler, app, prelude + "  db.users.create(name: \"x\").await\nend\n", "missing keyword active")
  negative(app_env, RUBY, compiler, app, prelude + "  db.users.create(name: \"x\", active: 1).await\nend\n", "keyword active for create expects bool")
  negative(app_env, RUBY, compiler, app, prelude + "  db.users.create(**ARGV).await\nend\n", "requires literal keyword arguments")
  negative(app_env, RUBY, compiler, app, prelude + "  Store.run(\"x\") do |other|\n    puts \"nested\"\n  end\nend\n", "nested runtime_owner scope")
  negative(app_env, RUBY, compiler, app, prelude + "  db.transaction do |tx|\n    db.transaction do |again|\n      puts \"nested\"\n    end.await\n  end.await\nend\n", "nested transaction scope")
  negative(app_env, RUBY, compiler, app, prelude + "  db.transaction do |tx|\n    Store.run(\"x\") do |other|\n      puts \"nested\"\n    end\n  end.await\nend\n", "nested runtime_owner scope")
  negative(app_env, RUBY, compiler, app, "require \"example/database\"\nresult = Store.run(\"x\") do |db|\n  puts \"x\"\nend\nresult.value!\n", "requires result scope")

  plugin = File.join(directory, "async_probe.rb")
  File.write(plugin, <<~'RUBY')
    native_surface 'mock::Probe', version: '1' do
      operation(:future, on: :class, args: [], returns: :future) { |_receiver, _args| 'async { () }' }
      operation(:await, on: :future, args: [], returns: :unit, requires: [:async]) { |future, _args| "(#{future}).await" }
      operation(:outcome, on: :class, args: [], returns: :outcome) { |_receiver, _args| '()' }
      operation(:value!, on: :outcome, args: [], returns: :int, requires: [:result]) { |_outcome, _args| '0' }
      operation(:scope, on: :class, args: [], yields: :context, returns: :unit, scope: %i[async result]) do |_receiver, _args, param, body|
        '{ let ' + param + ' = (); ' + body + ' }'
      end
      operation(:callback, on: :class, args: [], yields: :callback_context, returns: :unit) do |_receiver, _args, param, body|
        '{ let ' + param + ' = (); ' + body + ' }'
      end
    end
  RUBY
  probe = File.join(app, "outside_await.rb")
  File.write(probe, "rust_import 'mock::Probe', as: :Probe\nProbe.future.await\n")
  _out, error, status = command(app_env, RUBY, compiler, "emit", "--plugin", plugin, probe, chdir: app)
  raise "outside await was accepted: #{error}" if status.success? || !error.include?("requires async scope")
  File.write(probe, <<~RUBY)
    rust_import 'mock::Probe', as: :Probe
    def bad_helper
      Probe.future.await
      1
    end
    Probe.scope do |context|
      puts bad_helper
    end
  RUBY
  _out, error, status = command(app_env, RUBY, compiler, "emit", "--plugin", plugin, probe, chdir: app)
  raise "helper inherited async capability: #{error}" if status.success? || !error.include?("requires async scope")
  File.write(probe, <<~RUBY)
    rust_import 'mock::Probe', as: :Probe
    Probe.scope do |outer|
      Probe.callback do |inner|
        Probe.future.await
      end
    end
  RUBY
  _out, error, status = command(app_env, RUBY, compiler, "emit", "--plugin", plugin, probe, chdir: app)
  raise "sync callback inherited async capability: #{error}" if status.success? || !error.include?("requires async scope")
  File.write(probe, <<~RUBY)
    rust_import 'mock::Probe', as: :Probe
    Probe.scope do |outer|
      Probe.callback do |inner|
        Probe.outcome.value!
      end
    end
  RUBY
  _out, error, status = command(app_env, RUBY, compiler, "emit", "--plugin", plugin, probe, chdir: app)
  raise "sync callback inherited result capability: #{error}" if status.success? || !error.include?("requires result scope")

  order_plugin = File.join(directory, "order_probe.rb")
  File.write(order_plugin, <<~'RUBY')
    native_surface 'itoa::OrderProbe', version: '=1.0.19' do
      operation(:start, on: :class, args: [], returns: :probe) { |_receiver, _args| '{ println!("receiver"); 0_i64 }' }
      operation(:apply, on: :probe, args: [:string], kwargs: {first: :string, second: :string}, receiver_mode: :borrow, returns: :unit) do |_receiver, _args, _kwargs|
        '()'
      end
    end
  RUBY
  order_program = File.join(app, "order_probe.rb")
  File.write(order_program, <<~RUBY)
    rust_import 'itoa::OrderProbe', as: :OrderProbe
    def traced_pos
      puts 'pos'
      'p'
    end
    def traced_first
      puts 'first'
      'f'
    end
    def traced_second
      puts 'second'
      's'
    end
    OrderProbe.start.apply(traced_pos, second: traced_second, first: traced_first)
  RUBY
  order_output = checked(app_env, RUBY, compiler, "run", "--plugin", order_plugin, order_program, chdir: app)
  expect(order_output, "receiver\npos\nsecond\nfirst\n", "receiver-positional-keyword evaluation order")

  source = checked(app_env, RUBY, compiler, "emit", File.join(app, "cli.rb"), chdir: app)
  cargo = File.join(directory, "cancellation")
  FileUtils.mkdir_p(File.join(cargo, "src"))
  File.write(File.join(cargo, "Cargo.toml"), <<~TOML)
    [package]
    name = "ruby2rust_seaorm_cancellation"
    version = "0.1.0"
    edition = "2021"
    [dependencies]
    sea_orm = { package = "sea-orm", version = "=2.0.4", default-features = false, features = ["sqlx-sqlite", "runtime-tokio", "macros"] }
    tokio = { version = "=1.54.1", features = ["macros", "rt"] }
  TOML
  fixture = File.read(File.join(__dir__, "seaorm_cancellation.rs"))
  File.write(File.join(cargo, "src/main.rs"), source + "\n" + fixture)
  checked(environment.merge("CARGO_TARGET_DIR" => File.join(directory, "cargo-target")),
    "cargo", "test", "--offline", "--manifest-path", File.join(cargo, "Cargo.toml"),
    "seaorm_cancellation", chdir: directory)

  puts "SeaORM installed-gem CLI, independent schemas, errors, transaction guards, compiler diagnostics, and drop rollback passed."
end
