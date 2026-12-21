require "tmpdir"
require_relative "../lib/rustyruby/commands"

Cache = RustyRuby::BuildCache

def verify_isolation(root)
  # Deliberately predate both sources. Without the tracked project key,
  # Cargo can consider the first app fresh when building the second.
  %w[one two].each do |name|
    path = File.join(root, name)
    FileUtils.mkdir_p(File.join(path, "src"))
    File.write(File.join(path, "Cargo.toml"), "[package]\nname='same'\nversion='0.1.0'\nedition='2021'\n")
    source = File.join(path, "src/main.rs")
    File.write(source, "fn main() { println!(\"#{name}\"); }" + Cache::PROJECT_KEY)
    FileUtils.touch(source, mtime: Time.at(1))
  end
  %w[one two one].each do |name|
    path = File.join(root, name)
    Cache.with("gpui", path, {}) do |env|
      raise unless env.fetch("CARGO_BUILD_BUILD_DIR") == File.join(Cache.root, "gpui")
      system(env, "cargo", "build", "--offline", "--quiet", "--target-dir", "target", chdir: path, exception: true)
      raise unless Cache.sweep("gpui", :clean) == :busy
    end
    binary = File.join(path, "target", "debug", "same#{RbConfig::CONFIG['EXEEXT']}")
    raise "reused another application's binary" unless IO.popen([binary], &:read).strip == name
  end
end

Dir.mktmpdir("rustyruby-cache-test") do |tmp|
  ENV["XDG_CACHE_HOME"] = tmp
  ENV.delete("CARGO_BUILD_BUILD_DIR")
  ENV.delete("RUSTYRUBY_BUILD_CACHE")
  raise unless Cache.framework("gpui-kit" => "=0.13") == "gpui"
  raise unless Cache.framework("alias" => {package: "ratcn"}) == "ratcn"
  raise unless Cache.framework("serde" => "1").nil?
  verify_isolation(tmp)
  raise unless Cache.sweep("gpui", :prune) == :recent
  cache = File.join(Cache.root, "gpui")
  nested = File.join(cache, "debug", "build", "test.sqlite3")
  FileUtils.mkdir_p(File.dirname(nested))
  File.write(nested, "keep")
  raise unless Cache.sweep("gpui", :clean) == :protected && File.read(nested) == "keep"
  File.delete(nested)
  File.write(File.join(cache, "keep.sqlite"), "keep")
  FileUtils.touch(File.join(Cache.root, "gpui.lock"), mtime: Time.at(1))
  Cache.with("ratcn", tmp, {"CARGO_PROFILE_DEV_DEBUG" => "2"}) do |env|
    raise unless env.fetch("CARGO_PROFILE_DEV_DEBUG") == "2"
    raise unless env.fetch("CARGO_BUILD_BUILD_DIR") == File.join(Cache.root, "ratcn")
    raise if File.directory?(File.join(cache, "debug/build"))
  end
  raise unless File.read(File.join(cache, "keep.sqlite")) == "keep"
  raise unless File.executable?(File.join(tmp, "two/target/debug/same#{RbConfig::CONFIG['EXEEXT']}"))
  Cache.with("topcoat", tmp, {}) do |env|
    raise unless env.fetch("CARGO_BUILD_BUILD_DIR") == File.join(Cache.root, "topcoat")
  end
  ENV["RUSTYRUBY_BUILD_CACHE"] = "off"
  Cache.with("gpui", tmp, {}) { |env| raise if env.key?("CARGO_BUILD_BUILD_DIR") }
  ENV.delete("RUSTYRUBY_BUILD_CACHE")
  ENV["CARGO_BUILD_BUILD_DIR"] = tmp
  Cache.with("ratcn", tmp, {}) { |env| raise if env.key?("CARGO_BUILD_BUILD_DIR") }
  ENV.delete("CARGO_BUILD_BUILD_DIR")
  File.symlink(tmp, File.join(Cache.root, "ratcn"))
  Cache.with("ratcn", tmp, {}) { |env| raise if env.key?("CARGO_BUILD_BUILD_DIR") }
  raise unless Cache.sweep("ratcn", :clean).nil?
  puts "Build cache isolation, locking, expiry, preserved outputs and overrides passed."
end
