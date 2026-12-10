require "fileutils"
require "json"
require "open3"
require "rbconfig"
require "tmpdir"
ROOT = File.expand_path("..", __dir__)
RUBY = RbConfig.ruby
work = Dir.mktmpdir("ruby2rust-models-")
warn "Model artifacts: #{work}"
app = File.join(work, "app")
gems = File.join(work, "gems")
FileUtils.mkdir_p([app, gems, File.join(app, "config")])
FileUtils.cp_r(File.join(ROOT, "examples/sqlite/"), File.join(work, "legacy"))
%w[Gemfile Gemfile.lock schema.rb ruby2rust-locks].each { |file| FileUtils.cp_r(File.join(ROOT, "examples/sqlite", file), app) }
environment = {"CARGO_TARGET_DIR" => File.join(ROOT, "target/model-tests"), "LANG" => "en_US.UTF-8", "LC_ALL" => "en_US.UTF-8", "GEM_HOME" => gems, "GEM_PATH" => gems, "RUBYLIB" => nil, "RUBYOPT" => nil,
  "BUNDLE_GEMFILE" => nil, "BUNDLE_PATH" => nil, "BUNDLE_FROZEN" => "true",
  "RUSTUP_TOOLCHAIN" => "1.94.0", "CARGO_NET_OFFLINE" => "true", "DATABASE_URL" => nil,
  "RUBY2RUST_DATABASE_CONFIG" => nil, "RUBY2RUST_ENV" => nil, "RACK_ENV" => nil}
run = ->(directory, *args) { Open3.capture3(environment, *args, chdir: directory) }
checked = ->(directory, *args) {
  out, err, status = run.call(directory, *args)
  raise "#{args.inspect}: #{out}#{err}" unless status.success?
  out
}
[[ROOT, "ruby2rust.gemspec", "compiler.gem"], [File.join(ROOT, "packages/ruby2rust-seaorm"), "ruby2rust-seaorm.gemspec", "adapter.gem"]].each do |directory, spec, output|
  gem = File.join(work, output)
  checked.call(directory, RUBY, "-S", "gem", "build", spec, "--output", gem)
  checked.call(work, RUBY, "-S", "gem", "install", "--local", "--ignore-dependencies", "--no-document", gem)
end
File.write(File.join(app, "schema.rb"), <<~SOURCE)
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
    boolean :active
    integer :saves
    belongs_to :company
    before_save :normalize_email
    def normalize_email
      self.email = email.strip.downcase
      self.saves = saves + 1
    end
  end
SOURCE
File.write(File.join(app, "models.rb"), <<~SOURCE)
  require "ruby2rust/sqlite"
  command = ARGV.fetch(0, "")
  if command == "init"
    Database.install_schema
  elsif command == "create"
    company = Company.create(name: "Analytical Engines")
    contact = Contact.create(company_id: company.id, name: "Ada", email: " ADA@example.org ", active: true, saves: 0)
    puts contact.email
    puts contact.id
    contact.email = " CHANGED@example.org "
    contact.save
    puts contact.email
    contact.save
    puts contact.saves
    puts contact.company.name
    puts company.contacts.where(name: "Ada").to_a.length
  elsif command == "transaction"
    Database.transaction do
      company = Company.create(name: "Transaction Co")
      contact = Contact.create(company_id: company.id, name: "Grace", email: " GRACE@example.org ", active: true, saves: 0)
      puts contact.company.name
      puts company.contacts.where(name: "Grace").to_a.length
    end
  elsif command == "relation_only"
    pending = Contact.where(name: "Ada")
    puts "built"
  elsif command == "scope_escape"
    pending = Contact.where(name: "Ada")
    Database.with("sqlite::memory:") do |db|
      pending.to_a
    end
  elsif command == "pool_escape"
    contact = Contact.find(1)
    Database.transaction do
      contact.save
    end
  elsif command == "rollback"
    Database.transaction do
      company = Company.create(name: "Rolled Back")
      Contact.create(company_id: company.id, name: "Duplicate", email: "async@example.org", active: true, saves: 0)
    end
  elsif command == "bad_fk"
    Contact.create(company_id: 99999, name: "Orphan", email: "orphan@example.org", active: true, saves: 0)
  elsif command == "await"
    await do
      contact = Contact.find(1)
      contact.email = " ASYNC@example.org "
      contact.save
      puts contact.email
      company = contact.company
      puts company.contacts.where(name: "Ada").to_a.length
    end
  else
    contact = Contact.find(1)
    puts contact.email
  end
SOURCE
config = File.join(app, "config/database.yml")
File.write(config, "development:\n  adapter: sqlite3\n  database: contacts.sqlite # local database\n  pool: 3\n")
binary = File.join(app, "models")
checked.call(work, RUBY, File.join(gems, "bin/ruby2rust"), "build", File.join(app, "models.rb"), "--out", binary)
checked.call(app, binary, "init")
raise "create output" unless checked.call(app, binary, "create") == "ada@example.org\n1\nchanged@example.org\n3\nAnalytical Engines\n1\n"
raise "reload output" unless checked.call(app, binary) == "changed@example.org\n"
raise "independent data" unless checked.call(app, "python3", "-c", 'import sqlite3; print(sqlite3.connect("contacts.sqlite").execute("SELECT email FROM contacts").fetchone()[0])') == "changed@example.org\n"
raise "await output" unless checked.call(app, binary, "await") == "async@example.org\n1\n"
raise "transaction context" unless checked.call(app, binary, "transaction") == "Transaction Co\n1\n"
_, err, status = run.call(app, binary, "rollback")
raise "failed transaction" unless !status.success? && err.include?("constraint")
raise "rollback leaked" unless checked.call(app, "python3", "-c", 'import sqlite3; print(sqlite3.connect("contacts.sqlite").execute("SELECT count(*) FROM companies WHERE name=\'Rolled Back\'").fetchone()[0])') == "0\n"
raise "relation context missing" unless checked.call(app, binary, "relation_only") == "built\n"
_, err, status = run.call(app, binary, "scope_escape")
raise "relation escaped override" unless !status.success? && err.include?("connection_context")
_, err, status = run.call(app, binary, "pool_escape")
raise "pool escaped transaction" unless !status.success? && err.include?("pool_escape")
_, err, status = run.call(app, binary, "bad_fk")
raise "foreign key not enforced" unless !status.success? && err.include?("FOREIGN KEY")
File.write(config, "development:\n  adapter: sqlite3\n  database: second.sqlite\n")
_, err, status = run.call(app, binary)
raise "runtime relocation failed #{err}" unless !status.success? && err.include?("no such table") && File.exist?(File.join(app, "second.sqlite"))
File.write(config, "development:\n  adapter: <%= dangerous %>\n")
_, err, status = run.call(app, binary)
raise "unsafe config accepted" unless !status.success? && err.include?("configuration")
["development:\n  database: \"\n", "development:\n  url: sqlite::memory:\n  url: sqlite::memory:\n", "development:\n  url: sqlite::memory:\ndevelopment:\n  url: sqlite::memory:\n"].each do |invalid|
  File.write(config, invalid)
  _, err, status = run.call(app, binary)
  raise "invalid config accepted #{invalid.inspect}" unless !status.success? && err.include?("configuration") && !err.include?("panicked")
end
FileUtils.rm(config)
_, err, status = run.call(app, binary)
raise "missing config accepted" unless !status.success? && err.include?("cannot read")
puts "Installed model core checks passed"

File.write(File.join(app, "scoped.rb"), <<~SOURCE)
  require "ruby2rust/sqlite"
  Database.with(ARGV.fetch(0, "")) do |db|
    contact = Contact.find(1)
    puts contact.email
  end
SOURCE
scoped = File.join(app, "scoped")
checked.call(work, RUBY, File.join(gems, "bin/ruby2rust"), "build", File.join(app, "scoped.rb"), "--out", scoped)
raise "explicit-only scoped connection" unless checked.call(work, scoped, "sqlite://#{app}/contacts.sqlite") == "async@example.org\n"
puts "Scoped connection checks passed"

{
  "alias.rb" => ["Contact = Data.define(:name)\nrequire \"ruby2rust/sqlite\"\n", "conflicting native alias Contact"],
  "helper.rb" => ["require \"ruby2rust/sqlite\"\ndef lookup\n  Contact.find(1)\nend\nlookup\n", "requires application scope"],
  "nested.rb" => ["require \"ruby2rust/sqlite\"\nawait do\n  await do\n    Contact.find(1)\n  end\nend\n", "nested async scope"]
}.each do |file, (source, diagnostic)|
  File.write(File.join(app, file), source)
  _, err, status = run.call(work, RUBY, File.join(gems, "bin/ruby2rust"), "emit", File.join(app, file))
  raise "missing diagnostic #{diagnostic}: #{err}" unless !status.success? && err.include?(diagnostic)
end
puts "Model scope diagnostics passed"
