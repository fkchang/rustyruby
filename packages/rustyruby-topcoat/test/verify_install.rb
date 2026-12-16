# Run with Ruby 3.4+ and the core gem, Prism and Reline cached locally.
require "open3"
require "rbconfig"
require "tmpdir"

package = File.expand_path("..", __dir__)
dependencies = {"io-console" => ">= 0.8", "reline" => "~> 0.6", "prism" => "1.9.0", "rustyruby" => "0.0.1"}
archives = dependencies.map do |name, version|
  spec = Gem::Specification.find_all_by_name(name, version).find { |s| File.file?(s.cache_file) }
  abort "Missing cached gem for #{name} #{version}" unless spec
  spec.cache_file
end

Dir.mktmpdir("rustyruby-topcoat-install-") do |tmp|
  home = File.join(tmp, "gems")
  ruby_bin = File.dirname(RbConfig.ruby)
  gem = File.join(ruby_bin, "gem")
  cli = File.join(home, "bin", "rustyrb-topcoat")
  env = {
    "PATH" => [File.dirname(cli), ruby_bin, ENV.fetch("PATH")].join(File::PATH_SEPARATOR),
    "GEM_HOME" => home, "GEM_PATH" => home, "RUBYOPT" => nil, "RUBYLIB" => nil,
    "BUNDLE_GEMFILE" => nil, "TOPCOAT_DB" => nil
  }
  run = lambda do |dir, *cmd|
    out, err, status = Open3.capture3(env, *cmd, chdir: dir)
    abort "#{cmd.join(' ')} failed\n#{out}\n#{err}" unless status.success?
    out
  end
  archive = File.join(tmp, "rustyruby-topcoat.gem")
  run.call(package, gem, "build", "rustyruby-topcoat.gemspec", "--output", archive)
  run.call(tmp, gem, "install", "--no-document", "--local", *archives, archive)
  %w[tasks library roster].each do |name|
    dir = File.join(tmp, "#{name} example")
    run.call(tmp, cli, "new", dir, "--example", name)
    source = run.call(dir, cli, "emit")
    abort "No generated main" unless source.include?("#[tokio::main]")
    run.call(dir, cli, "test")
    binary = run.call(dir, cli, "build").strip
    abort "Missing #{name} binary" unless File.executable?(binary)
    puts "PASS installed #{name}"
  end
end
