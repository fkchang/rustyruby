require 'json'
require 'fileutils'
require 'open3'
require 'rbconfig'

root = File.expand_path(ARGV.fetch(0))
receipt = JSON.parse(File.read(File.join(root, 'receipt.json')))
source_root = File.expand_path('..', __dir__)
directory = File.join(root, 'native-controls')
FileUtils.mkdir_p(directory)
FileUtils.cp(File.join(source_root, 'experiments/gpui_kit/editor/fixture.py'), File.join(directory, 'fixture.py'))
environment = {'GEM_HOME' => receipt.fetch('gems'), 'GEM_PATH' => receipt.fetch('gems'),
  'RUBYLIB' => nil, 'RUBYOPT' => nil, 'BUNDLE_GEMFILE' => nil, 'RUSTUP_TOOLCHAIN' => '1.100.1'}
prepare = <<~'RUBY'
  require 'rustyruby/commands'
  require 'rustyruby/desktop/compiler'
  require 'fileutils'
  compiled = RustyRuby::Commands.program('app.rb')
  destination = ARGV.fetch(0)
  source = RustyRuby::Commands.write_cargo_project(compiled, destination)
  schema = RustyRuby::SeaORM::RubySchema.load('schema.rb')
  File.write(File.join(destination, 'schema.sql'), RustyRuby::SeaORM::Runtime.new(schema).ddl.join(";\n") + ";\n")
  File.open(File.join(destination, 'Cargo.toml'), 'a') do |file|
    file.puts "\n[dev-dependencies.gpui-kit]\nversion = \"=0.13.0\"\nfeatures = [\"test-support\"]\n\n[profile.dev]\ndebug = 0"
  end
  File.open(source, 'a') do |file|
    file.puts "#[cfg(test)] const FIXTURE: &str = #{File.join(destination, 'fixture.py').inspect};"
    file.puts "#[cfg(test)] const SCHEMA_SQL: &str = #{File.join(destination, 'schema.sql').inspect};"
    ARGV.drop(1).each { |path| file.puts File.read(path) }
  end
RUBY
stdout, stderr, status = Open3.capture3(environment, RbConfig.ruby, '-e', prepare, directory,
  File.join(source_root, 'experiments/gpui_kit/editor/tests/support.rs'), File.join(__dir__, 'gpui/project_desk.rs'), chdir: receipt.fetch('app'))
abort "Preparing native tests failed: #{stdout}#{stderr}" unless status.success?
lock = File.read(File.join(receipt.fetch('app'), 'rustyruby-locks', receipt.fetch('lock')))
File.write(File.join(directory, 'Cargo.lock'), lock)
target = File.join(source_root, 'target/gpui-kit-spike/target')
log = File.join(directory, 'test.log')
success = system('cargo', '+1.100.1', 'test', '--offline', '--manifest-path', File.join(directory, 'Cargo.toml'), '--target-dir', target, out: log, err: [:child, :out])
puts File.readlines(log).last(24).join
abort "Native control tests failed; #{log}" unless success
puts "Installed-package native controls passed: #{directory}"
