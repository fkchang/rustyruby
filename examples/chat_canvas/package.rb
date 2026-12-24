# Mac developer preview. Ship only runtime files and the three compiled programs.
require 'rubygems/package'
require 'fileutils'
require 'tmpdir'
require 'json'
require_relative 'source_gems'

abort 'Build on Apple Silicon macOS' unless RUBY_PLATFORM.start_with?('arm64-darwin')
Dir.chdir(__dir__)
spec = Gem::Specification.new do |s|
  s.name = 'redleader'
  s.version = '0.1.0.pre.1'
  s.license = 'MIT'
  s.authors = ['Forrest Chang']
  s.summary = 'Red Leader desktop preview for Claude Code and StreamWeaver'
  s.platform = Gem::Platform.new('arm64-darwin')
  s.required_ruby_version = '>= 3.3'
  s.executables = %w[redleader rustycanvas]
  SourceGems::VERSIONS.each { |name, version| s.add_dependency name, "= #{version}" }
  s.add_dependency 'webrick', '~> 1.9'
  s.add_dependency 'nokogiri', '~> 1.18'
  s.add_dependency 'rouge', '~> 4.6'
  s.add_dependency 'org-ruby', '~> 0.9'
end
out = File.expand_path('.build/preview')
FileUtils.mkdir_p(out)
Dir.mktmpdir do |stage|
  files = %w[agent.rb setup.rb platform.rb config.rb direction.rb isolate.rb journal.rb preview.rb render_ui.rb renderer.rb
             server.rb session.rb layout.json diagram-guide.md workspace.html view.html smoke.js panels.js details.js client.js view.js]
  files += Dir['hosted/*.{rb,md,html,js,mjs,css}', 'vendor/assets/*', '.build/Red Leader.app/Contents/**/*',
               '.build/{turn,match}/target/release/rustyruby_program'].reject { |f| File.directory?(f) }
  files.each do |name|
    target = File.join(stage,'examples/chat_canvas',name)
    FileUtils.mkdir_p(File.dirname(target))
    FileUtils.cp(name, target)
  end
  FileUtils.cp('../../LICENSE',stage)
  FileUtils.mkdir_p(File.join(stage,'bin'))
  FileUtils.cp(%w[bin/redleader bin/rustycanvas], File.join(stage,'bin'))
  Dir.chdir(stage) do
    native = 'examples/chat_canvas/.build'
    %w[turn/target/release/rustyruby_program match/target/release/rustyruby_program Red\ Leader.app/Contents/MacOS/Red\ Leader].each do |file|
      path = File.join(native,file)
      abort "Missing #{path}" unless File.executable?(path)
      system('strip','-x',path, exception:true)
      system('codesign','-s','-','--force',path,exception:true)
    end
    system('codesign','-s','-','--force',"#{native}/Red Leader.app",exception:true)
    spec.files = Dir.glob('**/*',File::FNM_DOTMATCH).select { |f| File.file?(f) }
    Gem::Package.build(spec, false, false, File.join(out,spec.file_name))
  end
end
