require 'fileutils'
require 'cgi'
require_relative 'compiler'

module EditorDSL
  ROOT = File.expand_path('../../..', __dir__)
  TARGET = File.join(ROOT, 'target/gpui-kit-spike/target')

  def self.build(directory, tests: false)
    directory = File.expand_path(directory)
    slug = File.basename(directory)
    raise ArgumentError, 'application directory must be a lowercase identifier' unless slug.match?(/\A[a-z][a-z0-9_]*\z/)
    compiled = compile(File.join(directory, 'app.rb'))
    destination = File.join(ROOT, "target/gpui-#{slug}")
    FileUtils.mkdir_p(destination)
    lock = File.read(File.join(__dir__, 'Cargo.lock')).sub('name = "rustyruby_contacts"', "name = \"rustyruby_#{slug}\"")
    File.write(File.join(destination, 'Cargo.lock'), lock)
    source = RustyRuby::Commands.write_cargo_project(compiled.program, destination)
    manifest = File.join(destination, 'Cargo.toml')
    contents = File.read(manifest).sub('name = "rustyruby_program"', "name = \"rustyruby_#{slug}\"")
    contents += "\n[dev-dependencies.gpui-kit]\nversion = \"=0.13.0\"\nfeatures = [\"test-support\"]\n\n[profile.dev]\ndebug = 0\n"
    File.write(manifest, contents)
    ddl = RustyRuby::SeaORM::Runtime.new(compiled.schema).ddl.join(";\n") + ";\n"
    File.write(File.join(destination, 'schema.sql'), ddl)
    if tests
      File.open(source, 'a') do |file|
        file.puts "#[cfg(test)] const FIXTURE: &str = #{File.join(__dir__, 'fixture.py').inspect};"
        file.puts "#[cfg(test)] const SCHEMA_SQL: &str = #{File.join(destination, 'schema.sql').inspect};"
        file.puts File.read(File.join(__dir__, 'tests/support.rs'))
        file.puts File.read(File.join(__dir__, "tests/#{slug}.rs"))
      end
    end
    puts "Generated #{source}"
    {slug: slug, destination: destination, manifest: manifest, title: compiled.title}
  end

  def self.launch(directory, database: nil)
    built = build(directory)
    database = File.expand_path(database || File.join(built[:destination], "#{built[:slug]}.sqlite"))
    abort 'Native build failed' unless system('cargo', '+1.100.1', 'build', '--locked', '--manifest-path', built[:manifest], '--target-dir', TARGET)
    binary = File.join(TARGET, "debug/rustyruby_#{built[:slug]}")
    exec(binary, database) unless RUBY_PLATFORM.include?('darwin')
    name = "Ruby #{built[:title]}"
    app = File.join(built[:destination], "#{name}.app")
    FileUtils.mkdir_p(File.join(app, 'Contents/MacOS'))
    FileUtils.cp(binary, File.join(app, 'Contents/MacOS/EditorApp'))
    File.write(File.join(app, 'Contents/Info.plist'), <<~PLIST)
      <?xml version="1.0" encoding="UTF-8"?>
      <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
      <plist version="1.0"><dict>
        <key>CFBundleName</key><string>#{CGI.escapeHTML(name)}</string>
        <key>CFBundleDisplayName</key><string>#{CGI.escapeHTML(name)}</string>
        <key>CFBundleIdentifier</key><string>dev.rustyruby.#{built[:slug]}</string>
        <key>CFBundleExecutable</key><string>EditorApp</string>
        <key>CFBundlePackageType</key><string>APPL</string>
        <key>CFBundleVersion</key><string>1</string>
        <key>NSHighResolutionCapable</key><true/>
      </dict></plist>
    PLIST
    abort 'Could not open app' unless system('open', app, '--args', database)
  end
end
