require 'yaml'

# Only the user's own config may enable a provider that loads executable code.
module CanvasConfig
  PATH = ENV['REDLEADER_CONFIG'] || ENV.fetch('RUSTYCANVAS_CONFIG') do
    File.join(ENV.fetch('XDG_CONFIG_HOME', File.expand_path('~/.config')), 'rustycanvas/config.yml')
  end
  abort 'Red Leader configuration must use an absolute path' unless PATH.start_with?('/')
  DATA = File.file?(PATH) ? YAML.safe_load_file(PATH) || {} : {}
  abort "Expected a mapping in #{PATH}" unless DATA.is_a?(Hash)
  CULTIV = DATA.dig('plugins','cultiv') || {}

  def self.path(value)
    return if value.nil?
    abort "Use an absolute path or ~/ in #{PATH}" unless value.is_a?(String) && value.start_with?('/', '~/')
    File.expand_path(value)
  end

  ROOT = path(CULTIV.fetch('root')) if CULTIV['enabled'] == true
  FLEET = path(CULTIV.fetch('fleet')) if CULTIV['enabled'] == true
  def self.cultiv? = CULTIV['enabled'] == true
  def self.project = path(DATA.dig('workspace','default_directory') || ENV['RUSTYCANVAS_LAUNCH_DIR']) || Dir.pwd
  def self.guidance = path(ENV['RUSTYCANVAS_GUIDANCE'] || DATA['guidance'])
  def self.stream_weaver
    path(ENV['SW_ROOT'] || DATA.dig('development','stream_weaver')) ||
      Gem::Specification.find_all_by_name('stream_weaver').find do |spec|
        File.file?(File.join(spec.full_gem_path, 'lib/stream_weaver/canvas/fragment.rb'))
      end&.full_gem_path || abort('Missing StreamWeaver fragment renderer. Run bin/redleader install.')
  end
end
