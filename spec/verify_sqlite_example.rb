require "fileutils"
require "json"
require "open3"
require "rbconfig"
require "tmpdir"

ROOT = File.expand_path("..", __dir__)
RUBY = RbConfig.ruby

def command(environment, directory, *argv)
  output, errors, status = Open3.capture3(environment, *argv, chdir: directory)
  [output, errors, status.exitstatus]
end

def checked(environment, directory, *argv)
  output, errors, status = command(environment, directory, *argv)
  raise "#{argv.join(' ')} failed (#{status}):\n#{output}#{errors}" unless status == 0
  output
end

def expect(actual, expected, label)
  raise "#{label}: expected #{expected.inspect}, got #{actual.inspect}" unless actual == expected
end

work = Dir.mktmpdir("ruby2rust-sqlite-example-")
warn "SQLite example artifacts: #{work}"
gems = File.join(work, "gems")
app = File.join(work, "app")
build_cwd = File.join(work, "other-cwd")
FileUtils.mkdir_p([gems, build_cwd, File.join(work, "config")])
FileUtils.cp_r(File.join(ROOT, "examples/sqlite"), app)
environment = {
  "GEM_HOME" => gems, "GEM_PATH" => gems, "RUBYLIB" => nil, "RUBYOPT" => nil,
  "RUBYGEMS_GEMDEPS" => nil, "BUNDLE_GEMFILE" => nil, "BUNDLE_PATH" => nil,
  "BUNDLE_FROZEN" => "true", "RUSTUP_TOOLCHAIN" => "1.94.0",
  "CARGO_NET_OFFLINE" => "true", "XDG_CONFIG_HOME" => File.join(work, "config")
}

compiler_gem = File.join(work, "ruby2rust-0.0.1.gem")
adapter_gem = File.join(work, "ruby2rust-seaorm-0.1.0.gem")
checked(environment, ROOT, RUBY, "-S", "gem", "build", "ruby2rust.gemspec", "--output", compiler_gem)
checked(environment, File.join(ROOT, "packages/ruby2rust-seaorm"), RUBY, "-S", "gem", "build",
  "ruby2rust-seaorm.gemspec", "--output", adapter_gem)
checked(environment, work, RUBY, "-S", "gem", "install", "--local", "--bindir", File.join(gems, "bin"),
  "--ignore-dependencies", "--no-document", compiler_gem, adapter_gem)
checked(environment, app, RUBY, "-S", "bundle", "check")

cli = File.join(gems, "bin/ruby2rust")
binary = File.join(app, "contacts")
checked(environment, build_cwd, RUBY, cli, "build", File.join(app, "contacts.rb"), "--out", binary)

database = File.join(work, "contacts.sqlite")
url = "sqlite://#{database}?mode=rwc"
run = ->(*arguments) { command(environment, app, binary, *arguments) }
expect(run.call("init", url), ["initialized\n", "", 0], "schema bootstrap")
expect(run.call("create", url, "Ada", "ada@example.org"), ["1\n", "", 0], "create")
expect(run.call("create", url, "Ada", "second@example.org"), ["2\n", "", 0], "same-name contact")
expect(run.call("find", url, "1"), ["Ada\nada@example.org\n", "", 0], "find in new process")
expect(run.call("filter", url, "Ada"), ["2\nada@example.org\nsecond@example.org\n", "", 0], "filter")
expect(run.call("update", url, "1", "ada.new@example.org"), ["ada.new@example.org\n", "", 0], "update")
expect(run.call("list", url), ["Ada\nAda\n", "", 0], "list")
expect(run.call("find", url, "999"), ["", "not_found\n", 1], "missing strict lookup")
expect(run.call("create", url, "Duplicate", "ada.new@example.org"), ["", "constraint\n", 1], "unique email")
expect(run.call("rollback", url, "Temporary", "temp@example.org"), ["rolled_back\n", "", 0], "requested rollback")
expect(run.call("filter", url, "Temporary"), ["0\n", "", 0], "rolled-back row absent")
expect(run.call("rollback", url, "Duplicate", "ada.new@example.org"), ["", "constraint\n", 1], "rollback insert failure")
expect(run.call("filter", "sqlite://#{work}/uninitialized.sqlite?mode=rwc", "Ada"), ["", "schema\n", 1], "missing table")

inspected = checked(environment, work, "python3", "-c", <<~PYTHON, database)
  import json, sqlite3, sys
  db = sqlite3.connect(sys.argv[1])
  print(json.dumps(db.execute("select id, name, email, active from contacts order by id").fetchall()))
PYTHON
expect(JSON.parse(inspected), [[1, "Ada", "ada.new@example.org", 1], [2, "Ada", "second@example.org", 1]],
  "independent SQLite contents")

missing = File.join(work, "missing-schema")
FileUtils.mkdir_p(missing)
%w[Gemfile Gemfile.lock contacts.rb].each { |file| FileUtils.cp(File.join(app, file), missing) }
output, errors, status = command(environment, build_cwd, RUBY, cli, "emit", File.join(missing, "contacts.rb"))
expect(status, 1, "missing schema build status")
expect(output, "", "missing schema build output")
raise "missing schema path absent: #{errors}" unless errors.include?(File.join(missing, "schema.rb"))

puts "Installed SQLite example checks passed"
