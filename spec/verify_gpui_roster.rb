require 'fileutils'
require 'json'
require 'open3'
require 'rbconfig'
require 'tmpdir'
require_relative '../examples/crew_roster/resource'
require_relative '../examples/gpui_roster/gpui_generator'
require_relative '../examples/gpui_roster/sync_ratcn'

resource = CrewRoster::RESOURCE
roster = File.expand_path('../examples/gpui_roster', __dir__)
generated = CrewRosterGPUI.files(resource).merge('schema.rb' => resource.schema_rb, 'sample_crew.csv' => resource.csv)
generated.each do |name, content|
  abort "Regenerate #{name} from the shared crew roster resource" unless File.binread(File.join(roster, name)) == content.b
end
source = generated.fetch("#{CrewRosterGPUI::DETAILS_DIR}/component.rs")
helpers = (resource.computed_fields + resource.validations).map(&:rust_source).join("\n\n")
abort 'Computed fields and validations must be emitted together in resource order' unless source.include?(helpers)
abort 'The GPUI bundle must contain the unmodified shared report implementation' unless source.include?(resource.screen.report.rust_source)

extended = CrewRoster::Resource.new(resource.model, table: resource.table) do
  resource.fields.each do |column|
    field column.name, column.type, required: column.required, label: column.label,
      min: column.min, searchable: column.searchable, sortable: column.sortable
  end
  field :shift_lead, :string, label: 'Shift Lead'
end
Dir.mktmpdir('gpui-roster-sync') do |dir|
  canonical, portable = %w[gpui ratcn].map { |name| File.join(dir, name) }
  FileUtils.mkdir_p([canonical, portable])
  CrewRosterSync.sync(canonical: canonical, portable: portable, resource: resource)
  details = File.join(canonical, CrewRosterGPUI::DETAILS_DIR)
  unrelated = File.join(details, 'notes.txt')
  File.write(unrelated, 'Keep this local note.')
  stale = CrewRosterGPUI::DETAILS_FILES.map { |name| File.join(details, name) }
  changed = CrewRosterSync.sync(canonical: canonical, portable: portable, check: true, resource: extended)
  abort 'Expected stale details without changes in check mode' unless (stale - changed).empty? && stale.all? { |path| File.file?(path) }
  CrewRosterSync.sync(canonical: canonical, portable: portable, resource: extended)
  unless stale.none? { |path| File.exist?(path) } && File.read(unrelated) == 'Keep this local note.'
    abort 'Empty computed fields must remove generated details only'
  end
  abort 'Unexpected details declaration for a resource without computed fields' if File.read(File.join(canonical, 'app.rb')).include?('details:')
end
root = File.expand_path('..', __dir__)
proof = File.join(root, 'target/gpui-crew-report-verification')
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
    File.write(File.join(destination, 'app.rb'), File.read(app).sub("require 'rustyruby/desktop'\n", ''))
    bundle = File.join(File.dirname(app), 'roster_computed')
    FileUtils.cp_r(bundle, destination) if File.directory?(bundle)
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
  app = File.join(roster, 'app.rb')
  env = {}
  ruby = [RbConfig.ruby, '-Ilib', '-Ipackages/rustyruby-seaorm/lib', '-Ipackages/rustyruby-gpui/lib']
  mode = 'source'
end

verify_extension = <<~'RUBY'
  require 'rustyruby/desktop/compiler'
  result = RustyRuby::Desktop.compile(ARGV.fetch(0))
  compiled = result.program
  editor = result.definitions.fetch(0)
  field = editor.fields.last
  unless editor.crud == %w[read update] && !compiled.source.include?('ActionSpec { id: "new_record"') &&
      !compiled.source.include?('ActionSpec { id: "delete_record"') &&
      field.column.name == 'shift_lead' && field.required && field.label == 'Shift Lead' &&
      editor.columns == %w[name role department hours shift_lead]
    abort 'An added required resource field did not reach the GPUI form and table'
  end
RUBY
Dir.mktmpdir('gpui-roster-resource') do |dir|
  extended_app = File.join(dir, 'app.rb')
  File.write(File.join(dir, 'schema.rb'), extended.schema_rb)
  File.write(extended_app, CrewRosterGPUI.render(extended).sub("require 'rustyruby/desktop'\n", ''))
  out, error, status = Open3.capture3(env, *ruby, '-e', verify_extension, extended_app)
  abort "Extended roster test failed: #{out}#{error}" unless status.success?
end
puts 'The GPUI roster matches the resource and compiles with an added required field.'

verify_native = lambda do |source, destination, test, check|
  FileUtils.mkdir_p(destination)
  out, error, status = Open3.capture3(env, *ruby, '-e', prepare, source, destination, fixture, support, test, mode)
  abort "Preparing native roster tests failed: #{out}#{error}" unless status.success?
  FileUtils.cp(File.join(root, 'packages/rustyruby-gpui/rustyruby/Cargo.lock'), File.join(destination, 'Cargo.lock'))
  log = File.join(proof, "#{mode}#{check}.log")
  success = system('cargo', '+1.100.1', 'test', '--manifest-path', File.join(destination, 'Cargo.toml'),
    '--target-dir', target, out: log, err: [:child, :out])
  puts File.readlines(log).last(24).join
  abort "Roster tests failed. #{log}" unless success
end

verify_native.call(app, directory, native_test, '')

variant_fields = resource.fields.map do |field|
  field.name == :role ? field.with(searchable: false, sortable: false) : field
end
variant_columns = Struct.new(:fields, :computed_fields).new(variant_fields, resource.computed_fields)
variant_screen = CrewRoster::Screen.new(variant_columns, :assignment, title: 'Crew Assignments') do
  search :department, label: 'Find an assignment'
  table :hours, :department, :name
  section 'Shift details', :hours, :department
  section 'Crew identity', :role, :name
  summary :overtime, :overtime_hours
end
variant = resource.dup
variant.define_singleton_method(:screen) { variant_screen }
Dir.mktmpdir('gpui-roster-layout') do |dir|
  FileUtils.cp(File.join(File.dirname(app), 'Gemfile'), dir) if mode == 'installed'
  files = CrewRosterGPUI.files(variant).merge('schema.rb' => resource.schema_rb, 'sample_crew.csv' => resource.csv)
  files.each do |name, content|
    path = File.join(dir, name)
    FileUtils.mkdir_p(File.dirname(path))
    File.binwrite(path, content)
  end
  layout_test = File.join(__dir__, 'gpui/roster_layout.rs')
  verify_native.call(File.join(dir, 'app.rb'), File.join(proof, 'variant-cargo'), layout_test, '-variant')
end

Dir.mktmpdir('gpui-roster-restricted') do |dir|
  FileUtils.cp(File.join(File.dirname(app), 'Gemfile'), dir) if mode == 'installed'
  File.write(File.join(dir, 'schema.rb'), extended.schema_rb)
  File.write(File.join(dir, 'sample_crew.csv'), extended.csv)
  restricted_app = File.join(dir, 'app.rb')
  File.write(restricted_app, CrewRosterGPUI.render(extended))
  verify_native.call(restricted_app, File.join(proof, 'restricted-cargo'), File.join(__dir__, 'gpui/roster_restricted.rs'), '-restricted')
end
