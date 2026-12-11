# Export a new comparison separately; published snapshots stay frozen.
require 'fileutils'
require_relative '../compiler'

destination = File.expand_path(ARGV.fetch(0))
FileUtils.mkdir_p(destination)
experiment = File.expand_path('../..', __dir__)
rust_files = []
%w[contacts projects].each do |name|
  path = File.join(experiment, name, 'app.rb')
  compiled = EditorDSL.compile(path)
  parsed = Struct.new(:title, :editors).new(compiled.title, compiled.definitions)
  generator = EditorDSL::Generator.new(parsed, compiled.schema, "#{name}.sqlite")
  FileUtils.cp(path, File.join(destination, "#{name}-app.rb"))
  output = File.join(destination, "#{name}-metadata.rs")
  File.write(output, "const APP_TITLE: &str = #{compiled.title.inspect};\n" + generator.metadata)
  rust_files << output
end
path = File.join(experiment, 'app.rb')
compiled = RustyRuby::Commands.program(path, plugins: [File.join(experiment, 'binding.rb')])
FileUtils.cp(path, File.join(destination, 'interactive-app.rb'))
output = File.join(destination, 'interactive-complete.rs')
File.write(output, compiled.source)
rust_files << output
abort 'rustfmt failed' unless system('rustfmt', '--edition', '2024', *rust_files)
puts "Exported comparison inputs to #{destination}"
