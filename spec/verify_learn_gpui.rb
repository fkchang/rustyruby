require 'fileutils'
require_relative '../lib/rustyruby/commands'

root = File.expand_path('..', __dir__)
proof = File.join(root, 'target/learn-gpui-verification')
ui = File.join(root, 'packages/rustyruby-learn/ui/gpui')
binding = File.join(root, 'packages/rustyruby-learn/rustyruby/bindings/learn_gpui.rb')
cargo = File.join(proof, 'test-cargo')
target = ENV.fetch('LEARN_GPUI_TARGET_DIR', File.join(proof, 'cargo-target'))
fixture = File.join(proof, 'fixture')
FileUtils.mkdir_p([proof, cargo])

def verify(log, *command, env: {})
  result = File.open(log, 'w') { |file| system(env, *command, out: file, err: [:child, :out]) }
  abort "#{command.first} failed. See #{log}" unless result
  puts "Passed #{File.basename(log)}"
end

verify(File.join(proof, 'fixture-build.log'), 'rustc', '+1.100.1', '--edition', '2021',
       File.join(ui, 'tests/fixture.rs'), '-o', fixture)
lifecycle = File.join(proof, 'lifecycle')
verify(File.join(proof, 'lifecycle-build.log'), 'rustc', '+1.100.1', '--edition', '2021', '--test',
       File.join(ui, 'tests/lifecycle.rs'), '-o', lifecycle)
verify(File.join(proof, 'lifecycle.log'), lifecycle, env: {'LEARN_GPUI_FIXTURE' => fixture})
if ENV['LEARN_CORE']
  verify(File.join(proof, 'shared-core.log'), lifecycle, '--ignored', '--exact', 'supplied_shared_core_runs_through_the_same_adapter')
end

program = RustyRuby::Commands.program(File.join(ui, 'app.rb'), plugins: [binding])
generated = RustyRuby::Commands.write_cargo_project(program, cargo)
File.open(generated, 'a') { |file| file.puts File.read(File.join(ui, 'tests/window_tests.rs')) }
FileUtils.cp(File.join(root, 'packages/rustyruby-gpui/rustyruby/Cargo.lock'), File.join(cargo, 'Cargo.lock'))
File.open(File.join(cargo, 'Cargo.toml'), 'a') do |file|
  file.puts "\n[dev-dependencies.gpui-kit]\nversion = \"=0.13.0\"\nfeatures = [\"test-support\"]\n\n[profile.dev]\ndebug = 0"
end
verify(File.join(proof, 'native-ui.log'), 'cargo', '+1.100.1', 'test',
       '--manifest-path', File.join(cargo, 'Cargo.toml'), '--target-dir', target,
       env: {'LEARN_GPUI_FIXTURE' => fixture})

puts 'Shared core integration skipped. Set LEARN_CORE, LEARN_ROOT, and LEARN_RUSTYRB to enable it.' unless ENV['LEARN_CORE']
