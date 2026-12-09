require "ruby2rust/process_stream"

def check_latency
  stream = ProcessStream.command(ARGV.fetch(0)).arg(ARGV.fetch(1)).arg(ARGV.fetch(2)).start
  slow = false
  read_error = false
  finished = false
  until finished
    before_ms = Process.clock_gettime(Process::CLOCK_MONOTONIC, :millisecond)
    event = stream.poll
    after_ms = Process.clock_gettime(Process::CLOCK_MONOTONIC, :millisecond)
    slow = true if after_ms - before_ms >= 200
    read_error = true if event.kind == "read_error"
    finished = true if event.kind == "exit" || event.kind == "signal" || event.kind == "spawn_error"
  end
  puts "slow:#{slow}"
  puts "read_error:#{read_error}"
  stream.close
  0
end

check_latency
