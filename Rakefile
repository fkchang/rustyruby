require_relative "script/target_cache"

namespace :target do
  desc "List rebuildable Cargo intermediates under this checkout's target/"
  task :sizes do
    TargetCache.run(:sizes)
  end

  desc "Remove Cargo intermediates idle for at least 7 days (override with DAYS=...)"
  task :prune do
    days = Integer(ENV.fetch("DAYS", "7"), 10)
    abort "DAYS must be positive" unless days.positive?
    TargetCache.run(:clean, before: Time.now - days * 86_400)
  end
end

desc "Remove Cargo intermediates under target/, keeping apps, databases and final binaries"
task :clean do
  TargetCache.run(:clean)
end

require_relative "lib/rustyruby/tasks"
