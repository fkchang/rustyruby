# Gems stay under the source checkout. Do not export GEM_HOME to Herdr,
# agent subprocesses, or project shells.
module SourceGems
  ROOT = File.join(__dir__, '.build', 'gems', RUBY_ENGINE, RbConfig::CONFIG.fetch('ruby_version'))
  SOURCES = {
    'slim_graph_r' => '7d38ac108ed57d6703ee1a9d065155b953fc66b6',
    'stream_weaver' => 'd77c1e97d7930fb8f28830c91f16034abbf19e08'
  }.freeze
  VERSIONS = {'slim_graph_r'=>'0.30.0', 'stream_weaver'=>'0.4.0'}.freeze
  STAMP = File.join(ROOT, 'installed')
  def self.signature = (SOURCES.values + VERSIONS.values).join("\n")
  def self.activate
    return unless File.file?(STAMP) && File.read(STAMP) == signature
    Gem.use_paths(ROOT, [ROOT, Gem.default_dir])
    VERSIONS.each { |name, version| gem name, "= #{version}" }
    true
  end
end
