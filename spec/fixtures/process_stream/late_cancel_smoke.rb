require "rustyruby/process_stream"

def check_late_cancel
  stream = ProcessStream.command(ARGV.fetch(0)).arg(ARGV.fetch(1)).arg("leader_exits").arg(ARGV.fetch(2)).start
  cutoff = false
  until cutoff
    event = stream.poll
    cutoff = event.kind == "read_error"
  end
  stream.cancel
  finished = false
  until finished
    event = stream.poll
    if event.kind == "cleanup_error" || event.kind == "process_error"
      puts "#{event.kind}:#{event.text}"
    elsif event.kind == "exit" || event.kind == "signal" || event.kind == "spawn_error"
      puts "#{event.kind}:#{event.exit_code}:#{event.signal_number}"
      finished = true
    end
  end
  stream.close
  0
end

check_late_cancel
