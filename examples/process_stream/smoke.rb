require "ruby2rust/process_stream"

def run_stream
  command = ProcessStream.command(ARGV.fetch(0))
  index = 1
  while index < ARGV.length
    command = command.arg(ARGV.fetch(index))
    index = index + 1
  end
  stream = command.start
  finished = false
  until finished
    event = stream.poll
    if event.kind == "line"
      puts "line:#{event.text}"
    elsif event.kind == "exit"
      puts "exit:#{event.exit_code}"
      finished = true
    elsif event.kind == "signal"
      puts "signal:#{event.signal_number}"
      finished = true
    elsif event.kind == "spawn_error"
      puts "spawn_error:#{event.text}"
      finished = true
    elsif event.kind == "read_error" || event.kind == "cleanup_error" || event.kind == "process_error"
      puts "#{event.kind}:#{event.text}"
    end
  end
  stream.close
  0
end

run_stream
