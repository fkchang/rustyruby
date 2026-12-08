require "rbconfig"

STDOUT.sync = true
STDERR.sync = true

case ARGV.fetch(0)
when "alternating"
  puts "out-one"
  sleep 0.03
  warn "err-two"
  sleep 0.03
  print "last-without-newline"
when "large"
  8_000.times { |index| puts "line-#{index}-#{'x' * 100}" }
when "invalid_utf8"
  STDOUT.write("\xFF\n".b)
when "nonzero"
  warn "problem"
  exit 7
when "empty"
when "idle"
  sleep 30
when "short_hold"
  sleep 1.5
when "holding"
  Process.spawn([RbConfig.ruby, RbConfig.ruby], __FILE__, "short_hold", out: STDOUT, err: STDERR)
when "resistant"
  ready = ARGV.fetch(1)
  trap("TERM") {}
  File.write(ready, "ready")
  sleep 30
when "signal"
  Process.kill("TERM", Process.pid)
when "inspect"
  puts "cwd=#{Dir.pwd}"
  puts "arg=#{ARGV.fetch(1)}"
  puts "token=#{ENV.fetch('PROCESS_STREAM_TOKEN', '')}"
  puts "bundle=#{ENV.key?('BUNDLE_GEMFILE')}"
  puts "stdin=#{STDIN.read.empty?}"
when "tree"
  path = ARGV.fetch(1)
  ready = "#{path}.ready"
  grandchild = Process.spawn([RbConfig.ruby, RbConfig.ruby], __FILE__, "resistant", ready,
    out: File::NULL, err: File::NULL)
  sleep 0.005 until File.exist?(ready)
  File.write(path, grandchild.to_s)
  puts "ready"
  sleep 30
when "leader_exits"
  path = ARGV.fetch(1)
  ready = "#{path}.ready"
  grandchild = Process.spawn([RbConfig.ruby, RbConfig.ruby], __FILE__, "resistant", ready,
    out: STDOUT, err: STDERR)
  sleep 0.005 until File.exist?(ready)
  File.write(path, grandchild.to_s)
  puts "ready"
end
