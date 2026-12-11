require "rustyruby/process_stream"

def run_example
  command = ProcessStream.command("/usr/bin/printf").arg("hello\n")
  command = command.cwd("/tmp").env("MODE", "test").unset_env("BUNDLE_GEMFILE")
  stream = command.start
  finished = false
  until finished
    event = stream.poll
    if event.kind == "line"
      puts event.text
    elsif event.kind == "exit" || event.kind == "signal" || event.kind == "spawn_error"
      finished = true
    elsif event.kind == "read_error" || event.kind == "cleanup_error" || event.kind == "process_error"
      warn event.text
    end
  end
  stream.close
  0
end

run_example
