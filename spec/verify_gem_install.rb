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
  %w[lib bin README.md rustyruby.gemspec].each { |file| FileUtils.cp_r(File.join(source, file), pkg) }
  FileUtils.mkdir_p(File.join(pkg, "docs"))
  %w[for_llms installed-workflow].each do |name|
    FileUtils.cp(File.join(source, "docs/#{name}.md"), File.join(pkg, "docs"))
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
  run.call(apps,"gem","install","--local","--no-document",File.join(pkg,"rustyruby-0.0.1.gem"))
  FileUtils.mv(pkg,File.join(tmp,"package-not-on-load-path"))
  cli=File.join(gemhome,"bin","rustyrb")
legacy_cli=File.join(gemhome,"bin","ruby2rust")
abort "missing executable alias" unless File.executable?(cli) && File.executable?(legacy_cli)
abort "alias help differs" unless run.call(apps, cli, "--help") == run.call(apps, legacy_cli, "--help")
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
  manifest=%q|{"features":{"parcel_rate":{"source":"lib/parcel_rate.rb"}}}|
  gemspec = "Gem::Specification.new do |s|\n  s.name = 'parcel_rate'\n  s.version = '0.1.0'\n  s.summary = 'Tiny parcel rate library'\n  s.authors = ['Fixture']\n  s.files = ['lib/parcel_rate.rb', 'features.json']\n  s.metadata['rustyruby.features'] = 'features.json'\nend\n"
  attempt.call("bundled",{"Gemfile"=>"source 'https://rubygems.org'\ngem 'rustyruby', '0.0.1'\ngem 'parcel_rate', path: 'parcel_rate'\n","main.rb"=>"require 'parcel_rate'\nputs ParcelRate.new(4).cost(9)\n","parcel_rate/parcel_rate.gemspec"=>gemspec,"parcel_rate/features.json"=>manifest,"parcel_rate/lib/parcel_rate.rb"=>"class ParcelRate\n  def initialize(rate)\n    @rate = rate\n  end\n\n  def cost(weight)\n    @rate * weight\n  end\nend\n"},"36\n",true)
end
