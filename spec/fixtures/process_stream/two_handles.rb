require "rustyruby/process_stream"

def check_two
  first = ProcessStream.command(ARGV.fetch(0)).arg("first").start
  second = ProcessStream.command(ARGV.fetch(0)).arg("second").start
  first.wait
  second.wait
  done_first = false
  done_second = false
  until done_first && done_second
    left = first.poll
    right = second.poll
    puts "first:#{left.text}" if left.kind == "line"
    puts "second:#{right.text}" if right.kind == "line"
    done_first = true if left.kind == "exit"
    done_second = true if right.kind == "exit"
  end
  first.close
  second.close
  0
end

check_two
