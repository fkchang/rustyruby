require "rustyruby/process_stream"

def check_environment
  command = ProcessStream.command(ARGV.fetch(0)).arg(ARGV.fetch(1)).arg("inspect")
    .arg("value with spaces").cwd(ARGV.fetch(2))
    .env("PROCESS_STREAM_TOKEN", "present").unset_env("BUNDLE_GEMFILE")
  stream = command.start
  finished = false
  until finished
    event = stream.poll
    puts event.text if event.kind == "line"
    finished = true if event.kind == "exit" || event.kind == "spawn_error"
  end
  stream.close
  0
end

check_environment
