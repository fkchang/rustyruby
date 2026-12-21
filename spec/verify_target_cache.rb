require "tmpdir"
require_relative "../script/target_cache"

def profile(root, name)
  cache = File.join(root, name)
  path = File.join(cache, "debug")
  FileUtils.mkdir_p(File.join(path, "deps"))
  File.write(File.join(cache, "CACHEDIR.TAG"), TargetCache::SIGNATURE)
  FileUtils.touch(File.join(path, ".cargo-lock"))
  File.write(File.join(path, "deps", "object.o"), "generated")
  File.write(File.join(path, "demo"), "keep")
  path
end

Dir.mktmpdir do |tmp|
  root = File.join(tmp, "target")
  regular = profile(root, "nested/.rustyruby/build")
  busy = profile(root, "busy")
  outside = profile(tmp, "outside")
  protected = profile(root, "database")
  unmarked = profile(root, "ordinary")
  recent = profile(root, "recent")
  shared = profile(root, "shared")
  File.rename(File.join(shared, ".cargo-lock"), File.join(shared, ".cargo-build-lock"))
  File.unlink(File.join(unmarked, "../CACHEDIR.TAG"))
  FileUtils.touch(File.join(protected, "deps", "data.sqlite3"))
  File.symlink(File.dirname(outside), File.join(root, "external"))
  File.symlink(outside, File.join(regular, "build"))
  FileUtils.touch(Dir[File.join(regular, "deps{,/*}")], mtime: Time.at(1))
  File.open(File.join(busy, ".cargo-lock"), "r+") do |lock|
    lock.flock(File::LOCK_EX)
    TargetCache.run(:sizes, root: root)
    raise "preview changed files" unless File.exist?(File.join(regular, "deps/object.o"))
    TargetCache.run(:clean, root: root, before: Time.now - 86_400)
    raise "old artifacts survived" if File.exist?(File.join(regular, "deps"))
    raise "recent artifacts removed" unless File.exist?(File.join(recent, "deps/object.o"))
    TargetCache.run(:clean, root: root)
    raise "cache survived" if File.exist?(File.join(recent, "deps"))
    raise "shared cache survived" if File.exist?(File.join(shared, "deps"))
    raise "binary lost" unless File.exist?(File.join(regular, "demo"))
    [outside, busy, protected, unmarked].each do |path|
      raise "unsafe removal in #{path}" unless File.exist?(File.join(path, "deps/object.o"))
    end
  end
end
puts "Target cache checks passed"
