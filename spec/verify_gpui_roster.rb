require 'fileutils'
require 'json'
require 'open3'
require 'rbconfig'

root = File.expand_path('..', __dir__)
proof = File.join(root, 'target/gpui-roster-verification')
fixture = File.join(root, 'experiments/gpui_kit/editor/fixture.py')
support = File.join(root, 'experiments/gpui_kit/editor/tests/support.rs')
native_test = File.join(__dir__, 'gpui/roster.rs')
target = ENV.fetch('RUSTYRUBY_COMPONENT_TARGET_DIR', File.join(root, 'target/gpui-kit-spike/target'))
directory = File.join(proof, 'test-cargo')
FileUtils.mkdir_p(directory)

prepare = <<~'RUBY'
  require 'rustyruby/desktop/compiler'
  app, destination, fixture, support, test, mode = ARGV
  compiled = if mode == 'installed'
    RustyRuby::Commands.program(app)
  else
    File.write(File.join(destination, 'app.rb'), File.read(app).delete_prefix("require 'rustyruby/desktop'\n"))
    RustyRuby::Desktop.compile(File.join(destination, 'app.rb'), schema_path: File.join(File.dirname(app), 'schema.rb')).program
  end
  schema = RustyRuby::SeaORM::RubySchema.load(File.join(File.dirname(app), 'schema.rb'))
  sql = File.join(destination, 'schema.sql')
  source = RustyRuby::Commands.write_cargo_project(compiled, destination)
  File.write(sql, RustyRuby::SeaORM::Runtime.new(schema).ddl.join(";\n") + ";\n")
  File.open(File.join(destination, 'Cargo.toml'), 'a') do |file|
    file.puts "\n[dev-dependencies.gpui-kit]\nversion = \"=0.13.0\"\nfeatures = [\"test-support\"]\n\n[profile.dev]\ndebug = 0"
  end
  File.open(source, 'a') do |file|
    file.puts "#[cfg(test)] const FIXTURE: &str = #{fixture.inspect};"
    file.puts "#[cfg(test)] const SCHEMA_SQL: &str = #{sql.inspect};"
    csv = File.join(File.dirname(app), 'sample_crew.csv')
    file.puts "#[cfg(test)] const SAMPLE_CSV: &str = include_str!(#{csv.inspect});"
    [support, test].each { |path| file.puts File.read(path) }
  end
RUBY

if ARGV.first
  receipt = JSON.parse(File.read(File.join(ARGV.first, 'receipt.json')))
  app = File.join(receipt.fetch('app'), 'app.rb')
  env = {'GEM_HOME' => receipt.fetch('gems'), 'GEM_PATH' => receipt.fetch('gems'),
    'RUBYLIB' => nil, 'RUBYOPT' => nil, 'BUNDLE_GEMFILE' => nil}
  ruby = [RbConfig.ruby]
  mode = 'installed'
else
  app = File.join(root, 'examples/gpui_roster/app.rb')
  env = {}
  ruby = [RbConfig.ruby, '-Ilib', '-Ipackages/rustyruby-seaorm/lib', '-Ipackages/rustyruby-gpui/lib']
  mode = 'source'
end

out, error, status = Open3.capture3(env, *ruby, '-e', prepare, app, directory, fixture, support, native_test, mode)
abort "Preparing native roster tests failed: #{out}#{error}" unless status.success?
FileUtils.cp(File.join(root, 'packages/rustyruby-gpui/rustyruby/Cargo.lock'), File.join(directory, 'Cargo.lock'))
log = File.join(proof, "#{mode}.log")
success = system('cargo', '+1.100.1', 'test', '--manifest-path', File.join(directory, 'Cargo.toml'),
  '--target-dir', target, out: log, err: [:child, :out])
puts File.readlines(log).last(22).join
abort "Roster tests failed. #{log}" unless success
