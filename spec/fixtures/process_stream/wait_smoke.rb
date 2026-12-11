require "rustyruby/process_stream"

def check_wait
  stream = ProcessStream.command(ARGV.fetch(0)).arg(ARGV.fetch(1)).arg(ARGV.fetch(2)).start
  stream.wait
  puts "waited"
  count = 0
  first = ""
  last = ""
  finished = false
  until finished
    event = stream.poll
    if event.kind == "line"
      count = count + 1
      first = event.text if count == 1
      last = event.text
    elsif event.kind == "read_error"
      puts "read_error:#{event.text}"
    elsif event.kind == "exit"
      puts "exit:#{event.exit_code}"
      finished = true
    elsif event.kind == "signal" || event.kind == "spawn_error"
      puts "#{event.kind}:#{event.text}"
      finished = true
    end
  end
  puts "lines:#{count}"
  puts "first:#{first}"
  puts "last:#{last}"
  stream.close
  0
end

check_wait
