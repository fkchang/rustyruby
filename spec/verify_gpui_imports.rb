require_relative '../experiments/gpui_kit/editor/tools'

root = File.expand_path('..', __dir__)
example = File.join(root, 'examples/project_desk')
source = File.read(File.join(example, 'app.rb')).sub("require 'rustyruby/desktop'", '')

def verify_project_desk(root, schema, source, slug, *filter)
  directory = File.join(root, 'target', slug)
  FileUtils.mkdir_p(directory)
  compiled = Dir.mktmpdir('project-desk-source-') do |temporary|
    path = File.join(temporary, 'app.rb')
    File.write(path, source)
    EditorDSL.compile(path, schema_path: schema)
  end

  RustyRuby::Commands.write_cargo_project(compiled.program, directory)
  FileUtils.cp(File.join(root, 'packages/rustyruby-gpui/rustyruby/Cargo.lock'), File.join(directory, 'Cargo.lock'))
  sql = File.join(directory, 'schema.sql')
  File.write(sql, RustyRuby::SeaORM::Runtime.new(compiled.schema).ddl.join(";\n") + ";\n")
  manifest = File.join(directory, 'Cargo.toml')
  File.open(manifest, 'a') { |file| file.puts "\n[dev-dependencies.gpui-kit]\nversion = \"=0.13.0\"\nfeatures = [\"test-support\"]\n\n[profile.dev]\ndebug = 0" }

  File.open(File.join(directory, 'src/main.rs'), 'a') do |file|
    file.puts "#[cfg(test)] const FIXTURE: &str = #{File.join(root, 'experiments/gpui_kit/editor/fixture.py').inspect};"
    file.puts "#[cfg(test)] const SCHEMA_SQL: &str = #{sql.inspect};"
    %w[experiments/gpui_kit/editor/tests/support.rs spec/gpui/project_desk.rs spec/gpui/imports.rs spec/gpui/actions.rs spec/gpui/layout_empty.rs].each { |path| file.puts File.read(File.join(root, path)) }
  end

  abort "Native #{slug} verification failed" unless system('cargo', '+1.100.1', 'test',
    '--manifest-path', manifest, '--target-dir', EditorDSL::TARGET, *filter)
end

schema = File.join(example, 'schema.rb')
verify_project_desk(root, schema, source, 'gpui-project_desk')
verify_project_desk(root, schema, source.sub(', review_dialog: true', ''), 'gpui-project_desk_direct',
  'picker_import_respects_app_configuration')
legacy = source.lines.reject { |line| line.include?('resizable_panels ') || line == "    table :name\n" }.join
verify_project_desk(root, schema, legacy, 'gpui-project_desk_fixed_list', 'fresh_project_empty_works_in_table_or_list')
