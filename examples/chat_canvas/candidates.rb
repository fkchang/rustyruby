# Prepare installable local artifacts for review. Never tag, push or publish.
require_relative 'dependencies'
out = File.expand_path('.build/preview',__dir__)
FileUtils.mkdir_p(out)
Dir.mktmpdir('rustycanvas-candidates') do |tmp|
  gem_command = [RbConfig.ruby, File.join(RbConfig::CONFIG.fetch('bindir'), 'gem')]
  SourceGems::SOURCES.each do |name,revision|
    file = Dependencies.build(tmp,name,revision,gem_command,{})
    FileUtils.cp(file,out)
  end
end
