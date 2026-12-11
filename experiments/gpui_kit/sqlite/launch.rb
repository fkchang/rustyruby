require_relative "build"

root = File.expand_path('../../..', __dir__)
build = File.join(root, 'target/gpui-sqlite-spike')
target = File.join(root, 'target/gpui-kit-spike/target')
database = File.expand_path(ARGV.first || File.join(build, 'profiles.sqlite'))
unless File.exist?(database)
  abort 'Fixture creation failed' unless system('python3', File.join(__dir__, 'fixture.py'), 'init', database)
end
abort 'Native build failed' unless system('cargo', '+1.100.1', 'build', '--locked', '--manifest-path',
  File.join(build, 'Cargo.toml'), '--target-dir', target)
binary = File.join(target, 'debug/rustyruby_profiles')
exec(binary, database) unless RUBY_PLATFORM.include?('darwin')

app = File.join(build, 'SQLite Profiles.app')
FileUtils.mkdir_p(File.join(app, 'Contents/MacOS'))
FileUtils.cp(binary, File.join(app, 'Contents/MacOS/SQLiteProfiles'))
File.write(File.join(app, 'Contents/Info.plist'), <<~PLIST)
  <?xml version="1.0" encoding="UTF-8"?>
  <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
  <plist version="1.0"><dict>
    <key>CFBundleName</key><string>SQLite Profiles</string>
    <key>CFBundleDisplayName</key><string>SQLite Profiles</string>
    <key>CFBundleIdentifier</key><string>dev.rustyruby.sqlite-profiles</string>
    <key>CFBundleExecutable</key><string>SQLiteProfiles</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>NSHighResolutionCapable</key><true/>
  </dict></plist>
PLIST
abort 'Could not open app' unless system('open', app, '--args', database)
