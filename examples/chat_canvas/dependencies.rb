require 'fileutils'
require 'rubygems/package'
require 'tmpdir'
require_relative 'registry'

# Source-only, run explicitly by the installer after confirmation.
module Dependencies
  module_function
  # Temporary source fallback until both versions are available on RubyGems.
  # Never bump a version in a contributor's checkout.
  def build(tmp,name,revision,gem,env)
    dir = File.join(tmp,name)
    system('git','init','-q',dir,exception:true)
    system('git','-C',dir,'fetch','--quiet','--depth=1',"https://github.com/fkchang/#{name}.git",revision,exception:true)
    system('git','-C',dir,'checkout','-q','--detach',revision,exception:true)
    version = SourceGems::VERSIONS.fetch(name)
    file = File.join(dir,'lib',name,'version.rb')
    if name == 'stream_weaver'
      File.write(file, File.read(file).sub('VERSION = "0.3.2"', %Q{VERSION = "#{version}"}))
    end
    output = File.join(tmp, "#{name}-#{version}.gem")
    system(env,*gem,'build',"#{name}.gemspec",'--output',output,chdir:dir,exception:true)
    spec = Gem::Package.new(output).spec
    abort "Unexpected gem from #{revision}" unless spec.name == name && spec.version.to_s == version
    output
  end

  def resolve(tmp,name,revision,gem,env,registry)
    package = registry.fetch(name,tmp)
    if package
      puts "Using verified RubyGems release #{File.basename(package)}"
      return package
    end

    puts "#{name} #{SourceGems::VERSIONS.fetch(name)} is unpublished. Building Git revision #{revision}."
    build(tmp,name,revision,gem,env)
  end

  def install(registry: Registry.new)
    root = SourceGems::ROOT
    FileUtils.mkdir_p(root)
    env = {'GEM_HOME'=>root, 'GEM_PATH'=>root, 'BUNDLE_GEMFILE'=>nil, 'RUBYOPT'=>nil, 'RUBYLIB'=>nil}
    gem = [RbConfig.ruby, File.join(RbConfig::CONFIG.fetch('bindir'), 'gem')]
    Dir.mktmpdir('rustycanvas-deps') do |tmp|
      # Some Rubies were built with Homebrew LLVM and require C23 headers.
      # Match the compiler for native gem builds only.
      if RbConfig::CONFIG['CC'] == 'gcc -std=gnu23' &&
         !system('gcc','-std=gnu23','-x','c','-fsyntax-only','/dev/null',err: File::NULL)
        clang = %w[/opt/homebrew/opt/llvm/bin/clang /usr/local/opt/llvm/bin/clang].find { |f| File.executable?(f) }
        abort 'This Ruby requires C23. Install Homebrew LLVM or use a Ruby built with the current Xcode tools.' unless clang
        File.symlink(clang,File.join(tmp,'gcc'))
        env['PATH'] = "#{tmp}:#{ENV.fetch('PATH')}"
      end
      SourceGems::SOURCES.each do |name, revision|
        output = resolve(tmp,name,revision,gem,env,registry)
        system(env,*gem,'install','--no-document',output,exception:true)
      end
      system(env,*gem,'install','--no-document','webrick:~>1.9','nokogiri:~>1.18','rouge:~>4.6','org-ruby:~>0.9','minitest:~>5.25',exception:true)
    end
    File.write(SourceGems::STAMP, SourceGems.signature)
  end
end
