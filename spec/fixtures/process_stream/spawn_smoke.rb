require "rustyruby/process_stream"

def check_spawn_failure
  stream = ProcessStream.command(ARGV.fetch(0)).start
  first = stream.poll
  puts "#{first.kind}:#{first.exit_code}"
  puts stream.poll.kind
  stream.cancel
  stream.close
  stream.close
  puts stream.poll.kind
  0
end

check_spawn_failure
