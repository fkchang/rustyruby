# Gems stay under the source checkout. Do not export GEM_HOME to Herdr,
# agent subprocesses, or project shells.
module SourceGems
  ROOT = File.join(__dir__, '.build', 'gems', RUBY_ENGINE, RbConfig::CONFIG.fetch('ruby_version'))
  SOURCES = {
    'slim_graph_r' => '7d38ac108ed57d6703ee1a9d065155b953fc66b6',
    'stream_weaver' => 'd77c1e97d7930fb8f28830c91f16034abbf19e08'
  }.freeze
  VERSIONS = {'slim_graph_r'=>'0.30.0', 'stream_weaver'=>'0.4.0'}.freeze
  CHECKSUMS = {
    'slim_graph_r'=>'54ff04045f9bb5e798872fee170e18f25397e594562705d4f8a9200e679d02fa',
    'stream_weaver'=>'346e95ae4b221fd5f7c31377a94b955932e3e84c90075607561ffe4b78a2fa20'
  }.freeze
  STAMP = File.join(ROOT, 'installed')
  def self.signature = (SOURCES.values + VERSIONS.values + CHECKSUMS.values).join("\n")
  def self.activate
    return unless File.file?(STAMP) && File.read(STAMP) == signature
    Gem.use_paths(ROOT, [ROOT, Gem.default_dir])
    VERSIONS.each { |name, version| gem name, "= #{version}" }
    true
  end
end
