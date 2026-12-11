require_relative "build"

root = File.expand_path('../..', __dir__)
build = File.join(root, 'target/gpui-kit-spike')
abort 'Native build failed' unless system('cargo', '+1.100.1', 'build', '--locked', '--manifest-path', File.join(build, 'Cargo.toml'))
binary = File.join(build, 'target/debug/rustyruby_program')
unless RUBY_PLATFORM.include?('darwin')
  exec(binary)
end

app = File.join(build, 'Ruby Intentions.app')
FileUtils.mkdir_p(File.join(app, 'Contents/MacOS'))
FileUtils.cp(binary, File.join(app, 'Contents/MacOS/RubyIntentions'))
File.write(File.join(app, 'Contents/Info.plist'), <<~PLIST)
  <?xml version="1.0" encoding="UTF-8"?>
  <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
  <plist version="1.0"><dict>
    <key>CFBundleName</key><string>Ruby Intentions</string>
    <key>CFBundleDisplayName</key><string>Ruby Intentions</string>
    <key>CFBundleIdentifier</key><string>dev.rustyruby.gpui-spike</string>
    <key>CFBundleExecutable</key><string>RubyIntentions</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>NSHighResolutionCapable</key><true/>
  </dict></plist>
PLIST
abort 'Could not open native app' unless system('open', app)
