require 'json'
require 'fileutils'
require 'open3'
require 'rbconfig'

installation = File.expand_path(ARGV.fetch(0))
receipt = JSON.parse(File.read(File.join(installation, 'receipt.json')))
root = File.expand_path('..', __dir__)
directory = File.join(installation, 'native-notebook')
fixture = File.join(root, 'experiments/gpui_kit/editor/fixture.py')
support = File.join(root, 'experiments/gpui_kit/editor/tests/support.rs')
native_test = File.join(__dir__, 'gpui/code_notebook.rs')
FileUtils.mkdir_p(directory)
environment = {'GEM_HOME' => receipt.fetch('gems'), 'GEM_PATH' => receipt.fetch('gems'),
  'RUBYLIB' => nil, 'RUBYOPT' => nil, 'BUNDLE_GEMFILE' => nil, 'RUSTUP_TOOLCHAIN' => '1.100.1'}

prepare = <<~'RUBY'
  require 'rustyruby/commands'
  require 'rustyruby/desktop/compiler'
  dir, fixture, support, test = ARGV
  source = RustyRuby::Commands.write_cargo_project(RustyRuby::Commands.program('app.rb'), dir)
  schema = RustyRuby::SeaORM::RubySchema.load('schema.rb')
  sql = File.join(dir, 'schema.sql')
  File.write(sql, RustyRuby::SeaORM::Runtime.new(schema).ddl.join(";\n") + ";\n")
  File.open(File.join(dir, 'Cargo.toml'), 'a') do |file|
    file.puts "\n[dev-dependencies.gpui-kit]\nversion = \"=0.13.0\"\nfeatures = [\"test-support\"]\n\n[profile.dev]\ndebug = 0"
  end
  File.open(source, 'a') do |file|
    file.puts "#[cfg(test)] const FIXTURE: &str = #{fixture.inspect};"
    file.puts "#[cfg(test)] const SCHEMA_SQL: &str = #{sql.inspect};"
    [support, test].each { |path| file.puts File.read(path) }
  end
RUBY

out, error, status = Open3.capture3(environment, RbConfig.ruby, '-e', prepare, directory,
  fixture, support, native_test, chdir: receipt.fetch('app'))
abort "Preparing native notebook tests failed: #{out}#{error}" unless status.success?
lock = File.join(root, 'packages/rustyruby-gpui/rustyruby/Cargo.lock')
FileUtils.cp(lock, File.join(directory, 'Cargo.lock'))
target = ENV.fetch('RUSTYRUBY_COMPONENT_TARGET_DIR', File.join(root, 'target/gpui-kit-spike/target'))
log = File.join(directory, 'test.log')
success = system('cargo', '+1.100.1', 'test', '--manifest-path', File.join(directory, 'Cargo.toml'),
  '--target-dir', target, out: log, err: [:child, :out])
puts File.readlines(log).last(26).join
abort "Native notebook tests failed. #{log}" unless success
