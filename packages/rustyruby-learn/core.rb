rust_import "os_pipe::ProcessStream", as: :ProcessStream
rust_import "base64::LearnWorkspace", as: :LearnWorkspace

action = ARGV.fetch(0, "")
root = ARGV.fetch(1, "")
id = ARGV.fetch(2, "")
compiler = ARGV.fetch(3, "")
workspace = ARGV.fetch(4, "")
revision = ARGV.fetch(5, "")
payload = ARGV.fetch(6, "")
stop_token = ARGV.fetch(7, "")

puts "version\t2"
if action == "catalog"
  puts "item\thello\tHello\tprogram"
  puts "action\thello\trun\tRun"
  puts "item\ttransform\tCollection transformation\tprogram"
  puts "action\ttransform\trun\tRun"
  puts "item\tnative-spec\tNative describe/it spec\tspec"
  puts "action\tnative-spec\trun-specs\tRun specs"
  puts "item\thello-exercise\tHello greeting exercise\texercise"
  puts "action\thello-exercise\tverify\tVerify exercise"
  exit 0
end

unless id == "hello" || id == "transform" || id == "native-spec" || id == "hello-exercise"
  puts "error\tunknown example"
  exit 2
end

if action == "select"
  puts "selected\t" + id
  exit 0
end

file = if id == "hello"
  "hello.rb"
elsif id == "transform"
  "transform.rb"
elsif id == "native-spec"
  "native_spec.rb"
else
  "hello_exercise.rb"
end
fixture = root + "/examples/" + file

if workspace == ""
  puts "error\tworkspace path required"
  exit 2
end

if action == "open"
  opened = LearnWorkspace.open(workspace, file, fixture)
  if opened.start_with?("error\t")
    puts opened
    exit 2
  end
  parts = opened.split("\t", -1)
  puts "revision\t" + parts.fetch(1)
  puts "source64\t" + parts.fetch(2)
  if id == "hello-exercise"
    puts "instruction\tChange the greeting to Hello, RustyRuby!"
    puts "expected64\t" + LearnWorkspace.encode("Hello, RustyRuby!\n")
  end
  exit 0
end

if action == "save" || action == "reset"
  outcome = if action == "save"
    LearnWorkspace.save(workspace, file, revision, payload)
  else
    LearnWorkspace.reset(workspace, file, revision, fixture)
  end
  puts outcome
  exit(outcome.start_with?("saved\t") ? 0 : 2)
end

unless action == "run" || action == "run-specs" || action == "verify"
  puts "error\tunknown action"
  exit 2
end
if (action == "run-specs" && id != "native-spec") ||
   (action == "verify" && id != "hello-exercise") ||
   (action == "run" && (id == "native-spec" || id == "hello-exercise"))
  puts "error\taction unavailable for example"
  exit 2
end
if compiler == ""
  puts "error\tcompiler path required"
  exit 2
end

if revision == ""
  puts "error\trevision required"
  exit 2
end
unless LearnWorkspace.valid_stop_token(stop_token)
  puts "error\tvalid stop token required"
  exit 2
end
path = LearnWorkspace.snapshot(workspace, file, revision)
if path.start_with?("error\t") || path.start_with?("conflict\t")
  puts path
  exit 2
end
if LearnWorkspace.stop_requested(stop_token)
  LearnWorkspace.finish_snapshot(workspace, path, false)
  puts "error\tstop already requested"
  exit 2
end

puts "started\t" + action + "\t" + id
command = ProcessStream.command(compiler)
command = command.arg(action == "run-specs" ? "test" : "run").arg(path)
stream = command.start
LearnWorkspace.begin_job

retained = 0
actual = ""
truncated = false
stream_error = false
finished = false
status = "failed"
exit_code = -1
cancel_reason = ""

until finished
  event = stream.poll
  kind = event.kind
  if kind == "line" || kind == "read_error" || kind == "cleanup_error" || kind == "process_error"
    line = event.text
    line = kind + ": " + line unless kind == "line"
    stream_error = true unless kind == "line"
    kept = ""
    line.chars.each_with_index do |character, _index|
      if retained < 4096
        kept = kept + character
        retained = retained + 1
      elsif !truncated
        puts "truncated\t4096"
        truncated = true
      end
    end
    if retained < 4096
      retained = retained + 1
      actual = actual + kept + "\n" if kind == "line"
      puts "output\t" + kept
    elsif kept != ""
      puts "output\t" + kept
    elsif !truncated
      puts "truncated\t4096"
      truncated = true
    end
  elsif kind == "exit"
    exit_code = event.exit_code
    status = exit_code == 0 ? "passed" : "failed"
    finished = true
  elsif kind == "signal"
    status = "signal"
    finished = true
  elsif kind == "spawn_error"
    puts "output\tCannot start RustyRuby compiler: " + event.text
    status = "spawn_error"
    finished = true
  elsif kind == "pending"
    if cancel_reason == "" && LearnWorkspace.stop_requested(stop_token)
      cancel_reason = "cancelled"
      stream.cancel
    elsif cancel_reason == "" && LearnWorkspace.job_expired
      cancel_reason = "timed_out"
      stream.cancel
    else
      LearnWorkspace.job_tick
    end
  end
end
stream.close

status = "stream_error" if status == "passed" && stream_error
status = cancel_reason unless cancel_reason == ""
if action == "verify"
  expected = "Hello, RustyRuby!\n"
  puts "expected64\t" + LearnWorkspace.encode(expected)
  puts "actual64\t" + LearnWorkspace.encode(actual)
  status = "failed" if status == "passed" && (actual != expected || truncated)
end
puts "result\t#{status}\t#{exit_code}"
LearnWorkspace.finish_snapshot(workspace, path, status != "passed")
