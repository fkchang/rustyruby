require "fileutils"
require_relative "../../lib/rustyruby/commands"

root = File.expand_path('../..', __dir__)
destination = File.join(root, 'target/gpui-kit-spike')
FileUtils.mkdir_p(destination)
FileUtils.cp(File.join(__dir__, 'Cargo.lock'), File.join(destination, 'Cargo.lock'))
app = ARGV.first || File.join(__dir__, 'app.rb')
result = RustyRuby::Commands.program(app, plugins: [File.join(__dir__, 'binding.rb')])
source = RustyRuby::Commands.write_cargo_project(result, destination)
manifest = File.join(destination, 'Cargo.toml')
File.open(manifest, 'a') do |file|
  file.puts "\n[dev-dependencies.gpui-kit]\nversion = \"=0.13.0\"\nfeatures = [\"test-support\"]"
  file.puts "\n[profile.dev]\ndebug = 0"
end
if File.expand_path(app) == File.join(__dir__, 'app.rb')
  File.open(source, 'a') { |file| file.puts File.read(File.join(__dir__, 'native_tests.rs')) }
end
puts "Generated #{source}"
puts "cargo +1.100.1 run --manifest-path #{manifest}"
