require "rustyruby/process_stream"

def check_poll
  stream = ProcessStream.command(ARGV.fetch(0)).arg(ARGV.fetch(1)).arg("idle").start
  before_ms = Process.clock_gettime(Process::CLOCK_MONOTONIC, :millisecond)
  event = stream.poll
  after_ms = Process.clock_gettime(Process::CLOCK_MONOTONIC, :millisecond)
  puts "kind:#{event.kind}"
  puts "exit_code:#{event.exit_code}"
  puts "fast:#{after_ms - before_ms < 200}"
  stream.cancel
  stream.close
  0
end

check_poll
