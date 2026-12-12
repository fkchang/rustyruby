require 'fileutils'
require 'json'
require 'tmpdir'
require_relative '../../../../lib/rustyruby/commands'

abort 'The app bundle target requires macOS.' unless RUBY_PLATFORM.include?('darwin')
root = File.expand_path('../../../..', __dir__)
proof = File.join(root, 'target/learn-edit-gpui-verification')
destination = File.expand_path(ARGV.fetch(0, File.join(proof, 'RustyRuby Examples.app')))
abort 'Usage: ruby build.rb [DESTINATION.app]' if ARGV.length > 1 || File.extname(destination) != '.app'
abort "Destination exists: #{destination}" if File.exist?(destination) || File.symlink?(destination)
target = ENV.fetch('LEARN_GPUI_TARGET_DIR', File.join(proof, 'cargo-target'))
binding = File.join(root, 'packages/rustyruby-learn/rustyruby/bindings/learn_gpui.rb')
FileUtils.mkdir_p([proof, File.dirname(destination)])

Dir.mktmpdir('learn-browser-cargo-', proof) do |cargo|
  program = RustyRuby::Commands.program(File.join(__dir__, 'app.rb'), plugins: [binding])
  RustyRuby::Commands.write_cargo_project(program, cargo)
  FileUtils.cp(File.join(root, 'packages/rustyruby-gpui/rustyruby/Cargo.lock'), File.join(cargo, 'Cargo.lock'))
  manifest = File.join(cargo, 'Cargo.toml')
  File.open(manifest, 'a') { |file| file.puts "\n[profile.dev]\ndebug = 0" }

  events = File.join(proof, 'bundle-cargo.jsonl')
  log = File.join(proof, 'bundle-build.log')
  success = system('cargo', '+1.100.1', 'build', '--manifest-path', manifest, '--target-dir', target,
    '--message-format=json-render-diagnostics', out: events, err: log)
  abort "Cargo build failed. See #{log}" unless success
  artifacts = File.foreach(events).filter_map do |line|
    event = JSON.parse(line)
    event['executable'] if event['reason'] == 'compiler-artifact' && event.dig('target', 'name') == 'rustyruby_program'
  end
  binary = artifacts.last || abort('Cargo did not produce the learning executable.')

  Dir.mktmpdir('.learn-browser-', File.dirname(destination)) do |staging|
    bundle = File.join(staging, 'bundle')
    contents = File.join(bundle, 'Contents')
    macos = File.join(contents, 'MacOS')
    FileUtils.mkdir_p(macos)
    FileUtils.cp(binary, File.join(macos, 'LearnBrowser'), preserve: true)
    plist = File.join(contents, 'Info.plist')
    File.write(plist, <<~XML)
      <?xml version="1.0" encoding="UTF-8"?>
      <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
      <plist version="1.0">
        <dict>
          <key>CFBundleExecutable</key><string>LearnBrowser</string>
          <key>CFBundleIdentifier</key><string>dev.rustyruby.learn-gpui</string>
          <key>CFBundleName</key><string>RustyRuby Examples</string>
          <key>CFBundlePackageType</key><string>APPL</string>
          <key>CFBundleVersion</key><string>1</string>
        </dict>
      </plist>
    XML
    abort 'Invalid app bundle plist.' unless system('/usr/bin/plutil', '-lint', plist)
    abort "Destination exists: #{destination}" if File.exist?(destination) || File.symlink?(destination)
    File.rename(bundle, destination)
  end
end
puts destination
