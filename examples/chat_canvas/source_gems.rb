# Gems stay under the source checkout. Do not export GEM_HOME to Herdr,
# agent subprocesses, or project shells.
module SourceGems
  ROOT = File.join(__dir__, '.build', 'gems', RUBY_ENGINE, RbConfig::CONFIG.fetch('ruby_version'))
  SOURCES = {
    'slim_graph_r' => '8cfe31522e29c320ac1428828131c3691ab951fe',
    'stream_weaver' => '5b31e813f2e401dd866bd1fd1d9753b2c484fc5f'
  }.freeze
  VERSIONS = {'slim_graph_r'=>'0.30.0', 'stream_weaver'=>'0.4.0'}.freeze
  CHECKSUMS = {
    'slim_graph_r'=>'fa386fe03e8908893b39b9263f14b44d10735ab975c2ff5366a8356cd3b4b81b',
    'stream_weaver'=>'5e2c112e77d5c7e5d07b3915707780f4dca040bbeb27566130b05098863831b9'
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
