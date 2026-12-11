require_relative '../experiments/gpui_kit/editor/tools'
root = File.expand_path('..', __dir__)
directory = File.join(root, 'target/gpui-project_desk')
FileUtils.mkdir_p(directory)
compiled = nil
Dir.mktmpdir('project-desk-source-') do |temporary|
  path = File.join(temporary, 'app.rb')
  File.write(path, File.read(File.join(root, 'examples/project_desk/app.rb')).sub("require 'rustyruby/desktop'", ''))
  compiled = EditorDSL.compile(path, schema_path: File.join(root, 'examples/project_desk/schema.rb'))
end
RustyRuby::Commands.write_cargo_project(compiled.program, directory)
FileUtils.cp(File.join(root, 'packages/rustyruby-gpui/rustyruby/Cargo.lock'), File.join(directory, 'Cargo.lock'))
File.write(File.join(directory, 'schema.sql'), RustyRuby::SeaORM::Runtime.new(compiled.schema).ddl.join(";\n") + ";\n")
File.open(File.join(directory, 'Cargo.toml'), 'a') { |f| f.puts "\n[dev-dependencies.gpui-kit]\nversion = \"=0.13.0\"\nfeatures = [\"test-support\"]\n\n[profile.dev]\ndebug = 0" }

File.open(File.join(directory, 'src/main.rs'), 'a') do |file|
  file.puts "#[cfg(test)] const FIXTURE: &str = #{File.join(root, 'experiments/gpui_kit/editor/fixture.py').inspect};"
  file.puts "#[cfg(test)] const SCHEMA_SQL: &str = #{File.join(directory, 'schema.sql').inspect};"
  %w[experiments/gpui_kit/editor/tests/support.rs spec/gpui/project_desk.rs spec/gpui/imports.rs].each { |path| file.puts File.read(File.join(root, path)) }
end
abort 'Native Project Desk verification failed' unless system('cargo', '+1.100.1', 'test', '--manifest-path', File.join(directory, 'Cargo.toml'), '--target-dir', EditorDSL::TARGET)
