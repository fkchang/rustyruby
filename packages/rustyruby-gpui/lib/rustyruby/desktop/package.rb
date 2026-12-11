require 'rustyruby/desktop'
require 'rustyruby/commands'
require 'fileutils'
require 'tmpdir'
require 'cgi'
require 'optparse'

module RustyRuby::Desktop
  def self.package(arguments)
    output = nil
    parser = OptionParser.new do |options|
      options.banner = 'Usage: rustyrb-desktop app.rb --out Name.app'
      options.on('--out PATH') { |path| output = File.expand_path(path) }
    end
    parser.parse!(arguments)
    abort parser.to_s unless arguments.one? && output&.end_with?('.app')
    abort 'macOS app bundling requires macOS; use rustyrb build on other platforms.' unless RUBY_PLATFORM.include?('darwin')
    entry = File.expand_path(arguments.first)
    abort "Output already exists: #{output}" if File.exist?(output)
    Dir.mktmpdir('rustyrb-desktop-package') do |directory|
      executable = File.join(directory, 'EditorApp')
      RustyRuby::Commands.build([entry, '--out', executable])
      bundle = File.join(directory, 'bundle.app')
      FileUtils.mkdir_p(File.join(bundle, 'Contents/MacOS'))
      FileUtils.cp(executable, File.join(bundle, 'Contents/MacOS/EditorApp'))
      name = File.basename(output, '.app')
      identifier = name.downcase.gsub(/[^a-z0-9]+/, '-')
      File.write(File.join(bundle, 'Contents/Info.plist'), <<~PLIST)
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict>
          <key>CFBundleName</key><string>#{CGI.escapeHTML(name)}</string>
          <key>CFBundleDisplayName</key><string>#{CGI.escapeHTML(name)}</string>
          <key>CFBundleIdentifier</key><string>dev.rustyruby.#{identifier}</string>
          <key>CFBundleExecutable</key><string>EditorApp</string>
          <key>CFBundlePackageType</key><string>APPL</string>
          <key>CFBundleVersion</key><string>1</string>
          <key>NSHighResolutionCapable</key><true/>
        </dict></plist>
      PLIST
      FileUtils.mv(bundle, output)
    end
    puts output
  end
end
