require "rustyruby/process_stream"

def check_cancel
  stream = ProcessStream.command(ARGV.fetch(0)).arg(ARGV.fetch(1)).arg(ARGV.fetch(3, "tree")).arg(ARGV.fetch(2)).start
  ready = false
  until ready
    event = stream.poll
    ready = event.kind == "line" && event.text == "ready"
  end
  stream.cancel
  stream.cancel
  finished = false
  until finished
    event = stream.poll
    if event.kind == "cleanup_error" || event.kind == "read_error" || event.kind == "process_error"
      puts "#{event.kind}:#{event.text}"
    elsif event.kind == "exit" || event.kind == "signal" || event.kind == "spawn_error"
      puts "#{event.kind}:#{event.exit_code}:#{event.signal_number}"
      finished = true
    end
  end
  stream.close
  stream.close
  puts "after:#{stream.poll.kind}"
  0
end

check_cancel
