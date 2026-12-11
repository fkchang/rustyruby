require "fileutils"
require_relative "../../../lib/rustyruby/commands"

root = File.expand_path('../../..', __dir__)
destination = File.join(root, 'target/gpui-sqlite-spike')
FileUtils.mkdir_p(destination)
lock = File.join(__dir__, 'Cargo.lock')
FileUtils.cp(lock, File.join(destination, 'Cargo.lock')) if File.exist?(lock)
result = RustyRuby::Commands.program(File.join(__dir__, 'app.rb'), plugins: [File.join(__dir__, 'binding.rb')])
source = RustyRuby::Commands.write_cargo_project(result, destination)
manifest = File.join(destination, 'Cargo.toml')
text = File.read(manifest).sub('name = "rustyruby_program"', 'name = "rustyruby_profiles"')
text += <<~TOML

  [dev-dependencies.gpui-kit]
  version = "=0.13.0"
  features = ["test-support"]

  [profile.dev]
  debug = 0
TOML
File.write(manifest, text)
if File.exist?(File.join(__dir__, 'native_tests.rs'))
  File.open(source, 'a') do |file|
    file.puts "#[cfg(test)] const FIXTURE: &str = #{File.join(__dir__, 'fixture.py').inspect};"
    file.puts File.read(File.join(__dir__, 'native_tests.rs'))
  end
end
puts "Generated #{source}"
