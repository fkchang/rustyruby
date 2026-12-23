# The gem already includes the compiled programs. The checkout also needs
# the pinned toolchain and local Ruby dependencies.
require 'tmpdir'
require_relative '../../lib/rustyruby/toolchain' if $PROGRAM_NAME == __FILE__

class CanvasSetup
  def initialize(source:, install:, yes: false)
    @source, @install, @yes = source, install, yes
    @missing = []
  end

  def run
    abort 'RustyCanvas currently targets Apple Silicon macOS.' unless RUBY_PLATFORM.start_with?('arm64-darwin')
    if @source
      abort "Select Ruby 3.4+ with your Ruby manager (found #{RUBY_VERSION})." if Gem::Version.new(RUBY_VERSION) < Gem::Version.new('3.4')
      puts "Compiler Ruby #{RUBY_VERSION} at #{RbConfig.ruby}"
      check('Xcode Command Line Tools', -> { ok?('xcode-select','-p') && ok?('xcrun','--find','clang') }) do
        system('xcode-select','--install')
        abort 'Finish the macOS installer and rerun bin/rustycanvas install.'
      end
      check_rust
      check('Private checkout gems from pinned StreamWeaver and SlimGraphR sources and RubyGems', method(:runtime?)) do
        system(runtime_ruby, '-EUTF-8', '-r', './dependencies', '-e', 'Dependencies.install', exception:true)
      end
    end
    check('Herdr Core (hc) for terminal tabs', -> { ok?('hc','--version') }) do
      script('https://releases.herdr.dev/core/install.sh','/bin/sh',{'HC_VERSION'=>'0.1.23'})
    end
    check('Claude Code for Claude tabs', -> { ok?('claude','--version') }) do
      script('https://claude.ai/install.sh','/bin/bash')
    end
    %w[codex pi].each { |name| puts "Optional #{name} · #{find(name) || 'absent'}" }
    if @missing.any?
      warn "Missing: #{@missing.join(', ')}"
      return false
    end
    if @source && @install
      puts 'Building RustyCanvas from this checkout. Cargo may download dependencies.'
      system('./run','--build-only',exception:true)
    end
    puts 'Ready. Start RustyCanvas in a project directory.'
    true
  end

  private

  def find(name)
    ENV.fetch('PATH').split(':').map { |dir| File.join(dir,name) }.find { |file| File.file?(file) && File.executable?(file) }
  end

  def ok?(*args)
    system(*args,out: File::NULL,err: File::NULL)
  end

  def check(label, available)
    ready = available.call
    puts "#{ready ? 'Found' : 'Missing'} · #{label}"
    return if ready
    if @install && (@yes || confirm(label))
      yield
      return if available.call
      warn "Installation did not make #{label} available"
    end
    @missing << label
  end

  def confirm(label)
    return false unless $stdin.tty?
    print "Install #{label}? [y/N] "
    $stdout.flush
    %w[y yes].include?($stdin.gets.to_s.strip.downcase)
  end

  def runtime_ruby = ENV.fetch('SW_RUBY','ruby')

  def runtime?
    ok?(runtime_ruby, '-EUTF-8', '-r', './source_gems', '-e',
        "exit 1 unless SourceGems.activate; require './server'; require 'minitest'")
  end

  def check_rust
    version = File.read('rust-toolchain.toml')[/channel = "([\d.]+)"/,1] or abort 'Missing Rust pin'
    tools = RustyRuby::Toolchain.new
    available = -> { tools.refresh && tools.versions.values.all? { |v| v.split[1] == version } }
    check("Rust #{version} and Cargo via rustup", available) do
      unless find('rustup')
        script('https://sh.rustup.rs','/bin/sh',{},'-y','--profile','minimal','--no-modify-path','--default-toolchain','none')
      end
      system('rustup','toolchain','install',version,'--profile','minimal','--no-self-update',exception:true)
    end
  end

  def script(url,shell,env={},*args)
    puts "Downloading #{url}"
    Dir.mktmpdir do |dir|
      file = File.join(dir,'installer')
      system('curl','--proto','=https','--tlsv1.2','-fsSL','-o',file,url,exception:true)
      system(env,shell,file,*args,exception:true)
    end
  end
end

if $PROGRAM_NAME == __FILE__
  abort 'Usage: bin/rustycanvas doctor | install [--yes]' unless [%w[doctor],%w[install],%w[install --yes]].include?(ARGV)
  exit CanvasSetup.new(source:true,install:ARGV.first=='install',yes:ARGV.last=='--yes').run
end
