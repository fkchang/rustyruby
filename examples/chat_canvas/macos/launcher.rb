require 'fileutils'
require 'json'
require 'open3'
require 'tmpdir'
require_relative '../platform'

class SpotlightLauncher
  ID = 'dev.rustyruby.redleader.launcher'
  ROOT = File.expand_path('../../..', __dir__)
  ASSETS = File.expand_path('..', __dir__)
  SETTINGS = %w[REDLEADER_CONFIG RUSTYCANVAS_CONFIG SW_ROOT XDG_CONFIG_HOME CARGO_HOME RUSTUP_HOME].freeze
  REGISTER = '/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister'

  def initialize(platform: RedLeaderPlatform.new)
    @platform = platform
    @target = platform.launcher
  end

  def install
    return unless @platform.desktop?
    verify_target
    FileUtils.mkdir_p(File.dirname(@target))
    Dir.mktmpdir('redleader-', File.dirname(@target)) do |temp|
      app = File.join(temp, 'Red Leader.app')
      build(app)
      replace(app)
    end
    system(REGISTER, '-f', @target) if File.executable?(REGISTER)
    system('/usr/bin/mdimport', '-i', @target)
    puts "Spotlight launcher installed at #{@target}"
  end

  private

  def verify_target
    return unless File.exist?(@target) || File.symlink?(@target)
    plist = File.join(@target, 'Contents/Info.plist')
    id, status = Open3.capture2('plutil', '-extract', 'CFBundleIdentifier', 'raw', plist)
    return if !File.symlink?(@target) && status.success? && id.strip == ID
    abort "A different application occupies #{@target}. Move it or use --no-launcher."
  end

  def build(app)
    contents = File.join(app, 'Contents')
    resources = File.join(contents, 'Resources')
    FileUtils.mkdir_p([resources, File.join(contents, 'MacOS')])
    FileUtils.cp(File.join(ASSETS, 'Red Leader.icns'), resources)
    write_plist(File.join(contents, 'Info.plist'))
    File.write(File.join(resources, 'launch.json'), JSON.generate(settings), perm: 0o600)
    system('xcrun', 'swiftc', '-O', '-framework', 'AppKit', File.join(__dir__, 'Launcher.swift'),
           '-o', File.join(contents, 'MacOS/Red Leader'), exception: true)
    system('codesign', '-s', '-', '--force', app, exception: true)
    system('codesign', '--verify', '--strict', app, exception: true)
  end

  def write_plist(plist)
    FileUtils.cp(File.join(ASSETS, 'Info.plist'), plist)
    system('plutil', '-replace', 'CFBundleIdentifier', '-string', ID, plist, exception: true)
    system('plutil', '-insert', 'LSUIElement', '-bool', 'YES', plist, exception: true)
    system('plutil', '-insert', 'CFBundleVersion', '-string', '1', plist, exception: true)
  end

  def settings
    log = File.join(@platform.logs, 'launcher.log')
    env = ENV.to_h.slice(*SETTINGS)
    env['PATH'] = search_path
    env['BUILD_RUBY'] = RbConfig.ruby
    env['SW_RUBY'] = runtime_ruby
    {checkout: ROOT, log: log, environment: env}
  end

  def search_path
    ENV.fetch('PATH').split(':').select do |dir|
      dir.start_with?('/') && !dir.start_with?('/tmp/', '/private/tmp/', '/var/folders/', '/private/var/folders/')
    end.uniq.join(':')
  end

  def runtime_ruby
    command = ENV.fetch('SW_RUBY', 'ruby')
    return command if command.start_with?('/')
    path, status = Open3.capture2(command, '-rrbconfig', '-e', 'print RbConfig.ruby')
    abort "Cannot locate #{command}" unless status.success? && File.executable?(path)
    path
  end

  def replace(app)
    previous = @target + '.previous'
    abort "Check the existing backup at #{previous}" if File.exist?(previous)
    File.rename(@target, previous) if File.exist?(@target)
    begin
      File.rename(app, @target)
    rescue SystemCallError
      File.rename(previous, @target) if File.exist?(previous)
      raise
    end
    FileUtils.remove_entry(previous) if File.exist?(previous)
  end
end
