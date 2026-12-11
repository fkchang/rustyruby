require 'fileutils'
require 'open3'
require 'rbconfig'
require 'tmpdir'
require 'json'
require 'digest'
$stdout.sync = true

source = File.expand_path('..', __dir__)
root = ENV['R2R_GPUI_WORK'] || Dir.mktmpdir('rustyruby-gpui-installed-')
gems = File.join(root, 'gems')
artifacts = File.join(root, 'artifacts')
app = File.join(root, 'project_desk')
[gems, artifacts, app].each { |directory| FileUtils.mkdir_p(directory) }
ruby = RbConfig.ruby
gem_command = File.join(File.dirname(ruby), 'gem')
run = lambda do |cwd, environment, *command|
  stdout, stderr, status = Open3.capture3(environment, *command, chdir: cwd)
  File.open(File.join(root, 'verification.log'), 'a') { |log| log.puts command.inspect, stdout, stderr }
  raise "#{command.inspect} failed: #{stdout}\n#{stderr}" unless status.success?
  stdout
end

packages = [[source, 'rustyruby', '0.0.1'],
  [File.join(source, 'packages/rustyruby-seaorm'), 'rustyruby-seaorm', '0.1.0'],
  [File.join(source, 'packages/rustyruby-gpui'), 'rustyruby-gpui', '0.1.0']]
archives = packages.map do |directory, name, version|
  archive = File.join(artifacts, "#{name}-#{version}.gem")
  run.call(directory, {}, ruby, gem_command, 'build', "#{name}.gemspec", '--output', archive)
  archive
end
%w[prism reline io-console bundler].each do |name|
  archive = Gem::Specification.find_by_name(name).cache_file
  raise "Missing local dependency archive #{archive}" unless File.file?(archive)
  archives << archive
end
environment = {'GEM_HOME' => gems, 'GEM_PATH' => gems, 'RUBYLIB' => nil, 'RUBYOPT' => nil,
  'BUNDLE_GEMFILE' => nil, 'RUSTUP_TOOLCHAIN' => '1.100.1', 'CARGO_PROFILE_DEV_DEBUG' => '0'}
installer = <<~'RUBY'
  require 'rubygems/installer'
  ARGV.each { |path| Gem::Installer.at(path, install_dir: ENV.fetch('GEM_HOME'), bin_dir: File.join(ENV.fetch('GEM_HOME'), 'bin'), wrappers: true, ignore_dependencies: true).install }
RUBY
run.call(root, environment, ruby, '-e', installer, *archives)
FileUtils.cp_r(File.join(source, 'examples/project_desk/.'), app)
run.call(app, environment, ruby, '-rbundler', '-rbundler/cli', '-e', 'Bundler::CLI.start(ARGV)', '--', 'lock', '--local')

prepare = <<~'RUBY'
  require 'rustyruby/commands'
  require 'json'
  compiled = RustyRuby::Commands.program('app.rb')
  File.write('emitted.rs', compiled.source)
  puts JSON.generate(compiled.dependencies)
RUBY
dependencies = JSON.parse(run.call(app, environment, ruby, '-e', prepare))
raise 'Generated app embeds the checkout path' if File.read(File.join(app, 'emitted.rs')).include?(source)
graph = Digest::SHA256.hexdigest(JSON.generate(dependencies.sort))[0, 20]
FileUtils.mkdir_p(File.join(app, 'rustyruby-locks'))
lock = File.read(File.join(source, 'packages/rustyruby-gpui/rustyruby/Cargo.lock'))
Dir.mktmpdir('gpui-lock-', root) do |cargo|
  run.call(app, environment, ruby, '-rrustyruby/commands', '-e', 'RustyRuby::Commands.write_cargo_project(RustyRuby::Commands.program("app.rb"), ARGV.fetch(0))', cargo)
  File.write(File.join(cargo, 'Cargo.lock'), lock)
  run.call(cargo, environment, 'cargo', '+1.100.1', 'metadata', '--format-version', '1')
  FileUtils.cp(File.join(cargo, 'Cargo.lock'), File.join(app, 'rustyruby-locks', "#{graph}.lock"))
end
cli = File.join(gems, 'bin/rustyrb')
puts "Installed package compiled declarations outside checkout: #{app}"
run.call(app, environment, ruby, cli, 'build', 'app.rb', '--out', 'project-desk', '--force')
binary = File.join(app, 'project-desk')
database = File.join(root, 'native-init.sqlite')
run.call(root, {}, binary, '--database', database, '--init-db')
sql = 'import sqlite3,sys,json; c=sqlite3.connect(sys.argv[1]); print(json.dumps([r[0] for r in c.execute("select name from sqlite_master where type=\'table\' order by name")]))'
tables = JSON.parse(run.call(root, {}, 'python3', '-c', sql, database))
raise "Missing native-created schema: #{tables}" unless (tables & %w[projects tasks]).sort == %w[projects tasks]
run.call(root, {}, 'python3', '-c', 'import sqlite3,sys; c=sqlite3.connect(sys.argv[1]); c.execute("insert into projects(name,description) values (?,?)", ("Preserve", "existing data")); c.commit()', database)
run.call(root, {}, binary, '--database', database, '--init-db')
count = run.call(root, {}, 'python3', '-c', 'import sqlite3,sys; print(sqlite3.connect(sys.argv[1]).execute("select count(*) from projects").fetchone()[0])', database).strip
raise 'Reinitialization changed existing rows' unless count == '1'
File.write(File.join(root, 'receipt.json'), JSON.pretty_generate(root: root, app: app, gems: gems, binary: binary, lock: "#{graph}.lock"))
puts "Installed gem build and native initialization passed. Receipt: #{File.join(root, 'receipt.json')}"
