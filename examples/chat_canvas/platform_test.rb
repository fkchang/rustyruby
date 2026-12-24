require 'minitest/autorun'
require 'fileutils'
require 'tmpdir'
require_relative 'setup'
require_relative 'macos/launcher'

class PlatformTest < Minitest::Test
  def setup
    @home = Dir.mktmpdir('Red Leader')
    @mac = RedLeaderPlatform.new(platform: 'arm64-darwin', home: @home, env: {})
  end

  def teardown = FileUtils.remove_entry(@home)

  def linux(env = {})
    RedLeaderPlatform.new(platform: 'x86_64-linux', home: @home, env: env)
  end

  def test_linux_paths_and_non_absolute_xdg_overrides
    platform = linux('XDG_DATA_HOME'=>'relative', 'XDG_STATE_HOME'=>'')
    assert_equal "#{@home}/.local/share/redleader/sessions", platform.sessions
    assert_equal "#{@home}/.local/share/redleader/standalone", platform.standalone
    assert_equal "#{@home}/.local/state/redleader/logs", platform.logs
    assert_equal "#{@home}/.config/redleader/config.yml", platform.config
    refute platform.launcher
  end

  def test_explicit_xdg_roots
    platform = linux('XDG_DATA_HOME'=>'/data', 'XDG_STATE_HOME'=>'/state', 'XDG_CONFIG_HOME'=>'/config')
    assert_equal '/data/redleader/sessions', platform.sessions
    assert_equal '/state/redleader/logs', platform.logs
    assert_equal '/config/redleader/config.yml', platform.config
  end

  def test_mac_preserves_both_session_locations_and_old_config
    support = "#{@home}/Library/Application Support"
    assert_equal "#{support}/RustyCanvas", @mac.sessions
    assert_equal "#{support}/RustyRuby Canvas", @mac.standalone
    FileUtils.mkdir_p("#{support}/RustyRuby Claude")
    assert_equal "#{support}/RustyRuby Claude", @mac.sessions
    assert_equal "#{@home}/Applications/Red Leader.app", @mac.launcher
    old = "#{@home}/.config/rustycanvas/config.yml"
    FileUtils.mkdir_p(File.dirname(old))
    File.write(old, '{}')
    assert_equal old, @mac.config
  end

  def test_linux_never_installs_or_invokes_apple_tools
    setup = CanvasSetup.new(source: true, install: true, yes: true, platform: linux)
    _, warning = capture_io { refute setup.run }
    assert_includes warning, 'No installation performed'
    SpotlightLauncher.new(platform: linux).install
    assert_empty Dir.children(@home)
  end

  def test_installer_refuses_to_replace_an_unrelated_app
    skip 'Requires plutil' unless RedLeaderPlatform.new.desktop?
    FileUtils.mkdir_p(File.join(@mac.launcher, 'Contents'))
    file = File.join(@mac.launcher, 'Contents/Info.plist')
    FileUtils.cp(File.join(__dir__, 'Info.plist'), file)
    capture_io { assert_raises(SystemExit) { SpotlightLauncher.new(platform: @mac).install } }
    assert File.exist?(file)
  end
end
