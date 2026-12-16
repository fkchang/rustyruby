require 'fileutils'
require 'json'
require 'open3'
require 'rbconfig'
require_relative '../examples/project_manager/resource'
require_relative '../examples/gpui_roster/gpui_generator'

root = File.expand_path('..', __dir__)
receipt_path = File.expand_path(ARGV.first) if ARGV.first
receipt = JSON.parse(File.read(receipt_path)) if receipt_path
proof = receipt_path ? File.dirname(receipt_path) : File.join(root, 'target/gpui-tasks-verification/source')
portable = receipt ? receipt.fetch('app') : File.join(proof, 'project_manager')
resource = ProjectManager::RESOURCE
files = CrewRosterGPUI.files(resource)
abort 'Tasks should need only the shared desktop runtime' unless files.keys == ['app.rb']
FileUtils.mkdir_p(portable) unless receipt
files.merge('schema.rb' => resource.schema_rb, 'sample_tasks.csv' => resource.csv).each do |name, text|
  path = File.join(portable, name)
  File.binwrite(path, text) unless receipt
  abort "Portable Task file differs from the resource: #{name}" unless File.binread(path) == text.b
end

destination = File.join(proof, 'test-cargo')
variant_dir = File.join(proof, 'title-variant')
crew_app = File.join(proof, 'gpui_roster')
crew_dir = File.join(proof, 'crew-compatibility')
FileUtils.mkdir_p([destination, variant_dir, crew_app, crew_dir])
%w[app.rb schema.rb roster_computed].each { |name| FileUtils.cp_r(File.join(root, 'examples/gpui_roster', name), crew_app) }
%w[Gemfile Gemfile.lock].each { |name| FileUtils.cp(File.join(portable, name), crew_app) } if receipt
variant = resource.dup
variant.define_singleton_method(:fields) { resource.fields.sort_by { |field| field.name == :project ? 0 : 1 } }
File.write(File.join(variant_dir, 'schema.rb'), resource.schema_rb)
File.write(File.join(variant_dir, 'app.rb'), CrewRosterGPUI.render(variant).sub("require 'rustyruby/desktop'\n", ''))

prepare = <<~'RUBY'
  require 'digest'
  require 'rustyruby/commands'
  require 'rustyruby/desktop/compiler'

  app, destination, variant, crew, crew_dir, fixture, support, test, release, mode = ARGV
  compile = lambda do |path|
    if mode == 'installed'
      RustyRuby::Commands.program(path)
    else
      source_path = File.join(File.dirname(path), 'desktop-source.rb')
      File.write(source_path, File.read(path).sub("require 'rustyruby/desktop'\n", ''))
      RustyRuby::Desktop.compile(source_path).program
    end
  end
  compiled = compile.call(app)
  packages = %w[rustyruby rustyruby-seaorm rustyruby-gpui]
  unless release.empty? || packages.all? { |package| Gem.loaded_specs.fetch(package).version.to_s == release }
    abort 'Task compiler did not load the selected installed release'
  end
  metadata = RustyRuby::Desktop.compile(variant).definitions.fetch(0)
  abort 'Title fell back to the first declared text field' unless metadata.fields.first.column.name == 'project' && metadata.title == 'title'
  crew_program = compile.call(crew)
  RustyRuby::Commands.write_cargo_project(crew_program, crew_dir)
  app_key = ->(program) { program.source[/const APP_DATA_KEY: &str = "([^"]+)";/, 1] }
  task_key = "tasks-#{Digest::SHA256.hexdigest('Tasks')[0, 8]}"
  abort 'Wrong default data identity' unless app_key.call(compiled) == task_key && app_key.call(crew_program) == 'crew-roster-52db26f4'
  puts "Task data key #{task_key} and Crew data key #{app_key.call(crew_program)}"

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
    file.puts "#[cfg(test)] const SAMPLE_CSV: &str = include_str!(#{File.join(File.dirname(app), 'sample_tasks.csv').inspect});"
    [support, test].each { |path| file.puts File.read(path) }
  end
RUBY

if receipt
  gems = receipt.fetch('gems')
  env = {'GEM_HOME' => gems, 'GEM_PATH' => gems, 'RUBYLIB' => nil, 'RUBYOPT' => nil, 'BUNDLE_GEMFILE' => nil}
  ruby = [RbConfig.ruby]
  mode = 'installed'
else
  env = {}
  ruby = [RbConfig.ruby, '-Ilib', '-Ipackages/rustyruby-seaorm/lib', '-Ipackages/rustyruby-gpui/lib']
  mode = 'source'
end
out, error, status = Open3.capture3(env, *ruby, '-e', prepare, File.join(portable, 'app.rb'), destination,
  File.join(variant_dir, 'app.rb'), File.join(crew_app, 'app.rb'), crew_dir,
  File.join(root, 'experiments/gpui_kit/editor/fixture.py'), File.join(root, 'experiments/gpui_kit/editor/tests/support.rs'),
  File.join(__dir__, 'gpui/tasks.rs'), (receipt || {}).fetch('release', ''), mode)
abort "Preparing Task tests failed: #{out}#{error}" unless status.success?
puts out

target = ENV.fetch('RUSTYRUBY_COMPONENT_TARGET_DIR', File.join(root, 'target/gpui-kit-spike/target'))
FileUtils.cp(File.join(root, 'packages/rustyruby-gpui/rustyruby/Cargo.lock'), File.join(destination, 'Cargo.lock'))
success = system('cargo', '+1.100.1', 'test', '--manifest-path', File.join(destination, 'Cargo.toml'), '--target-dir', target)
abort 'Native Task tests failed' unless success
