# The session directory is also a Herdr identity. Keep the exact macOS
# paths used by earlier releases, including the pre-RustyCanvas preview.
class RedLeaderPlatform
  def initialize(platform: RUBY_PLATFORM, home: Dir.home, env: ENV)
    @platform, @home, @env = platform, home, env
  end

  def mac? = @platform.include?('darwin')
  def desktop? = @platform.start_with?('arm64-darwin')
  def launcher = mac? ? File.join(@home, 'Applications', 'Red Leader.app') : nil

  def config
    base = xdg('XDG_CONFIG_HOME', '.config')
    legacy = File.join(base, 'rustycanvas', 'config.yml')
    File.file?(legacy) ? legacy : File.join(base, 'redleader', 'config.yml')
  end

  def sessions
    return File.join(data, 'sessions') unless mac?
    legacy = File.join(data, 'RustyRuby Claude')
    File.directory?(legacy) ? legacy : File.join(data, 'RustyCanvas')
  end

  def standalone
    File.join(data, mac? ? 'RustyRuby Canvas' : 'standalone')
  end

  def logs
    return File.join(@home, 'Library', 'Logs', 'Red Leader') if mac?
    File.join(xdg('XDG_STATE_HOME', '.local/state'), 'redleader', 'logs')
  end

  private

  def data
    return File.join(@home, 'Library', 'Application Support') if mac?
    File.join(xdg('XDG_DATA_HOME', '.local/share'), 'redleader')
  end

  def xdg(key, fallback)
    value = @env[key]
    value&.start_with?('/') ? value : File.join(@home, fallback)
  end
end
