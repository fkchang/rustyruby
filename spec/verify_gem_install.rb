# frozen_string_literal: true

# From the checkout: ruby spec/verify_gem_install.rb (requires Ruby 3.4+ and Rust).
# Builds the distribution, not the sample apps in this checkout.
require "fileutils"
require "tmpdir"
require "open3"
require "rbconfig"
source = File.expand_path("..", __dir__)
Dir.mktmpdir("rustyruby-clean-install-") do |tmp|
  pkg=File.join(tmp,"package"); apps=File.join(tmp,"apps"); gemhome=File.join(tmp,"gems")
  FileUtils.mkdir_p([pkg,apps,gemhome])
  # Stage exactly what the gemspec declares, including the bundled guides.
  files = Dir.chdir(source) { Gem::Specification.load("rustyruby.gemspec").files }
  (files + ["rustyruby.gemspec"]).each do |name|
    target = File.join(pkg, name)
    FileUtils.mkdir_p(File.dirname(target))
    FileUtils.cp(File.join(source, name), target)
  end
  rubybin=File.dirname(RbConfig.ruby)
  env={"PATH"=>[File.join(gemhome,"bin"),rubybin,File.expand_path("~/.cargo/bin"),"/usr/bin","/bin","/usr/sbin","/sbin"].join(":"),"GEM_HOME"=>gemhome,"GEM_PATH"=>gemhome,"RUBYLIB"=>nil,"RUBYOPT"=>nil,"BUNDLE_GEMFILE"=>nil,"BUNDLE_USER_HOME"=>File.join(tmp,"bundle"),"CARGO_NET_OFFLINE"=>"true"}
  run=lambda do |dir,*argv|
    out,err,st=Open3.capture3(env,*argv,chdir:dir)
    puts "#{argv.join(" ")} => #{st.exitstatus} #{out.strip}"
    abort err unless st.success?
    out
  end
  run.call(pkg,"gem","build","rustyruby.gemspec")
  %w[io-console reline].each do |name|
    dependency = Gem::Specification.find_by_name(name).cache_file
    abort "Cache #{name} locally before running the offline install check" unless File.file?(dependency)
    run.call(apps, "gem", "install", "--local", "--no-document", dependency)
  end
  run.call(apps,"gem","install","--local","--no-document",File.join(pkg,"rustyruby-0.0.1.gem"))
  FileUtils.mv(pkg,File.join(tmp,"package-not-on-load-path"))
  cli=File.join(gemhome,"bin","rustyrb")
  legacy_cli=File.join(gemhome,"bin","ruby2rust")
  abort "missing executable alias" unless File.executable?(cli) && File.executable?(legacy_cli)
  abort "alias help differs" unless run.call(apps, cli, "--help") == run.call(apps, legacy_cli, "--help")
  guides = run.call(apps, cli, "skills", "install").lines.map(&:chomp)
  abort "missing installed skills" unless guides.size == 4 && guides.all? { |path| File.file?(path) }
  guide = File.join(gemhome, "gems/rustyruby-0.0.1/docs/agent-development.md")
  abort "missing agent guide" unless File.file?(guide)
  abort "missing map guidance" unless File.read(File.join(apps, ".agents/skills/rustyruby/SKILL.md")).include?("map --compact")
  tools_doc = File.join(File.dirname(guide), "developer-tools.md")
  abort "missing developer tools guide" unless File.file?(tools_doc)
  run.call(apps, cli, "test", "--max-allocs", "0", File.join(source, "experiments/spec_workflow/test"))
  filter = File.join(source, "examples/agent_tools/normalize.rb")
  run.call(apps, cli, "verify", filter)
  run.call(apps, cli, "parity", "--cases", "8", filter)
  run.call(apps, cli, "map", "--source", "--compact", filter)
  attempt=lambda do |name,files,expected,bundled=false|
    dir=File.join(apps,name); FileUtils.mkdir_p(dir)
    files.each {|path,body| pathname=File.join(dir,path); FileUtils.mkdir_p(File.dirname(pathname)); File.write(pathname,body) }
    run.call(dir,"bundle","lock","--local") if bundled
    run.call(dir,cli,"build","--out","app","main.rb")
    actual=run.call(dir,"./app")
    abort "Output mismatch: #{actual.inspect} != #{expected.inspect}" unless actual == expected
    puts "PASS #{name}"
  end
  attempt.call("single",{"main.rb"=>"def square(n)\n  n * n\nend\nputs square(7)\n"},"49\n")
  attempt.call("multifile",{"main.rb"=>"require_relative 'lib/stock'\nputs Stock.new(6).total(7)\n","lib/stock.rb"=>"class Stock\n  def initialize(quantity)\n    @quantity = quantity\n  end\n\n  def total(cost)\n    @quantity * cost\n  end\nend\n"},"42\n")
  attempt.call("typed_hashes", {"main.rb" => <<~RUBY}, "4\n")
    data = Hash.of(Symbol, Hash.of(Symbol, Integer)).new
    data[:scores] = {}
    data.fetch(:scores)[:wins] = 3
    row = data.fetch(:scores)
    row[:wins] += 1
    puts data.fetch(:scores).fetch(:wins)
  RUBY
  attempt.call("results", {"main.rb" => <<~RUBY, "input.txt" => "hello"}, "true\nhello\n")
    def load(path)
      returns Result.of(String, IOError)
      text = File.read_result(path).value!
      Ok(text)
    end
    missing = load("missing.txt")
    puts missing.err?
    present = load("input.txt")
    case present
    in Ok(text)
      puts text
    in Err(error)
      puts error.message
    end
  RUBY
  attempt.call("text_processing", {"main.rb" => File.read(File.join(source, "examples/programs/text_processing.rb"))}, "Selected: alice, carol\n")
  attempt.call("iteration", {"main.rb" => File.read(File.join(source, "examples/programs/iteration.rb"))}, "0: Alice\n1: Bob\ntick 0\ntick 1\ntick 2\n2\n3\n4\nstarted at 2\n")
  attempt.call("aggregation", {"main.rb" => File.read(File.join(source, "examples/programs/aggregation.rb"))}, "Total: 248\nPassing: 2\nAny excellent: true\nAll positive: true\nNone zero: true\n")
  manifest=%q|{"features":{"parcel_rate":{"source":"lib/parcel_rate.rb"}}}|
  gemspec = "Gem::Specification.new do |s|\n  s.name = 'parcel_rate'\n  s.version = '0.1.0'\n  s.summary = 'Tiny parcel rate library'\n  s.authors = ['Fixture']\n  s.files = ['lib/parcel_rate.rb', 'features.json']\n  s.metadata['rustyruby.features'] = 'features.json'\nend\n"
  attempt.call("bundled",{"Gemfile"=>"source 'https://rubygems.org'\ngem 'rustyruby', '0.0.1'\ngem 'parcel_rate', path: 'parcel_rate'\n","main.rb"=>"require 'parcel_rate'\nputs ParcelRate.new(4).cost(9)\n","parcel_rate/parcel_rate.gemspec"=>gemspec,"parcel_rate/features.json"=>manifest,"parcel_rate/lib/parcel_rate.rb"=>"class ParcelRate\n  def initialize(rate)\n    @rate = rate\n  end\n\n  def cost(weight)\n    @rate * weight\n  end\nend\n"},"36\n",true)
end
