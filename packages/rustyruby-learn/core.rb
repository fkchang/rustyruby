rust_import "os_pipe::ProcessStream", as: :ProcessStream
rust_import "base64::LearnWorkspace", as: :LearnWorkspace

def action_for(kind)
  if kind == "spec"
    ["run-specs", "Run specs"]
  elsif kind == "exercise"
    ["verify", "Verify exercise"]
  else
    ["run", "Run"]
  end
end

def progress_record(completed, course_ids)
  next_id = "-"
  completed_ids = completed.split(",", -1)
  course_ids.each do |lesson_id|
    next_id = lesson_id if next_id == "-" && !completed_ids.include?(lesson_id)
  end
  "progress\t" + next_id + "\t" + (completed == "" ? "-" : completed)
end

action = ARGV.fetch(0, "")
root = ARGV.fetch(1, "")
id = ARGV.fetch(2, "")
compiler = ARGV.fetch(3, "")
workspace = ARGV.fetch(4, "")
revision = ARGV.fetch(5, "")
payload = ARGV.fetch(6, "")
stop_token = ARGV.fetch(7, "")

# One compiled catalog owns fixture paths, presentation, action kind, and goals.
# Empty optional fields avoid a second ID/action policy in either UI.
examples = [
  ["hello", "hello.rb", "Hello", "Start here", "program", "", "", ""],
  ["transform", "transform.rb", "Collection transformation", "Start here", "program", "", "", ""],
  ["native-spec", "native_spec.rb", "Native describe/it spec", "Start here", "spec", "", "", ""],
  ["hello-exercise", "hello_exercise.rb", "Hello greeting exercise", "Start here", "exercise",
    "Change the greeting to Hello, RustyRuby!", "Hello, RustyRuby!\n", ""],
  ["aggregation", "aggregation.rb", "Collection totals", "Everyday Ruby", "program", "", "", ""],
  ["optional", "optional.rb", "Optional values", "Everyday Ruby", "program", "", "", ""],
  ["results", "results.rb", "Result-based errors", "Everyday Ruby", "program", "", "", ""],
  ["parallel", "parallel.rb", "Parallel tasks", "Everyday Ruby", "program", "", "", ""],
  ["raw-spec", "raw_spec.rb", "Test a Rust function", "Rust interop", "spec", "", "", "lessons_plugin.rb"],
  ["interop", "interop.rb", "Format with itoa", "Rust interop", "program", "", "", "lessons_plugin.rb"],
  ["text-processing", "text_processing.rb", "Clean up names", "Ruby idioms", "program", "", "", ""],
  ["iteration", "iteration.rb", "Iteration helpers", "Ruby idioms", "program", "", "", ""],
  ["top-scores", "top_scores.rb", "Top five scores", "Ruby idioms", "program", "", "", ""],
  ["crew-report", "crew_report.rb", "Count crew shifts", "Ruby idioms", "program", "", "", ""],
  ["range-scores", "range_scores.rb", "Ranges and steps", "Ruby idioms", "program", "", "", ""],
  ["crew-badges", "crew_badges.rb", "Case and loop", "Ruby idioms", "program", "", "", ""],
  ["method-arguments", "method_arguments.rb", "Defaults and keywords", "Ruby idioms", "program", "", "", ""],
  ["struct-records", "struct_records.rb", "Struct records", "Ruby idioms", "program", "", "", ""],
  ["data-records", "data_records.rb", "Data records", "Ruby idioms", "program", "", "", ""],
  ["vault-labels", "vault_labels.rb", "Format vault labels", "Ruby idioms", "program", "", "", ""],
  ["crew-manifest", "crew_manifest.rb", "Crew manifest", "Ruby idioms", "program", "", "", ""],
  ["vault-log", "vault_log.rb", "Read and write a log", "Ruby idioms", "program", "", "", ""],
  ["safe-dial", "safe_dial.rb", "Numeric helpers", "Ruby idioms", "program", "", "", ""],
  ["shift-clock", "shift_clock.rb", "Dates and durations", "Ruby idioms", "program", "", "", ""],
  ["crew-draw", "crew_draw.rb", "Draw a crew", "Ruby idioms", "program", "", "", ""],
  ["guest-list", "guest_list.rb", "Sets and guest lists", "Ruby idioms", "program", "", "", ""],
  ["dispatch-note", "dispatch_note.rb", "Settings to JSON", "Ruby idioms", "program", "", "", ""],
  ["crew-directory", "crew_directory.rb", "Look up the crew", "Ruby idioms", "program", "", "", ""],
  ["optional-readings", "optional_readings.rb", "Missing or false?", "Ruby idioms", "program", "", "", ""],
  ["crew-roll-call", "crew_roll_call.rb", "Crew roll call", "Ruby idioms", "program", "", "", ""],
  ["crew-badge-settings", "crew_badge_settings.rb", "Build a crew badge", "Ruby idioms", "program", "", "", ""],
  ["crew-standby", "crew_standby.rb", "Choose a standby", "Ruby idioms", "program", "", "", ""],
  ["crew-badge-scan", "crew_badge_scan.rb", "Scan crew badges", "Ruby idioms", "program", "", "", ""],
  ["crew-pipeline", "crew_pipeline.rb", "Check in the crew", "Ruby idioms", "program", "", "", ""],
  ["crew-shift", "crew_shift.rb", "Update a shift", "Ruby idioms", "program", "", "", ""],
  ["crew-queue", "crew_queue.rb", "Manage the crew queue", "Ruby idioms", "program", "", "", ""],
  ["crew-changes", "crew_changes.rb", "Update shift hours", "Ruby idioms", "program", "", "", ""],
  ["crew-handoff", "crew_handoff.rb", "Hand over the controls", "Ruby idioms", "program", "", "", ""],
  ["crew-signals", "crew_signals.rb", "Decode a crew signal", "Ruby idioms", "program", "", "", ""],
  ["crew-rounds", "crew_rounds.rb", "Walk the route", "Ruby idioms", "program", "", "", ""],
  ["crew-pass", "crew_pass.rb", "Pass the badge formatter", "Ruby idioms", "program", "", "", ""],
  ["crew-batches", "crew_batches.rb", "Plan crew pickups", "Ruby idioms", "program", "", "", ""],
  ["crew-totals", "crew_totals.rb", "Report by department", "Ruby idioms", "program", "", "", ""],
  ["task-intake", "task_intake.rb", "Read a task list", "Ruby idioms", "program", "", "", ""],
  ["uni-hello", "uni_hello.rb", "Name the agent", "Getting started", "exercise",
    "Set the agent to Mira so the badge line matches the target.", "Agent Mira opens vault 7\n", "",
    "Interpolation puts the right agent and vault number in one message.",
    "Change the agent string; leave the interpolation in place."],
  ["uni-collections", "uni_collections.rb", "Count the cargo", "Getting started", "exercise",
    "Sum all crate weights so the total load is 35.", "Vault load: 35\n", "",
    "Summing a collection keeps the cargo total tied to its entries.",
    "Call .sum on weights instead of taking one crate."],
  ["uni-optional", "uni_optional.rb", "Read the alarm", "Getting started", "exercise",
    "Report that the alarm reading exists even though its value is false.", "Alarm recorded: true\n", "",
    "A false alarm is recorded data, while nil means the reading is missing.",
    "Check for nil, then invert that answer."],
  ["uni-result", "uni_result.rb", "Unlock with Result", "Getting started", "exercise",
    "Use a valid entry so the Ok branch prints Vault code: 50.", "Vault code: 50\n", "",
    "Result makes a valid code and a rejection different paths.",
    "Choose an entry that yields 50 through the Ok branch."],
  ["uni-parallel", "uni_parallel.rb", "Sweep in parallel", "Getting started", "exercise",
    "Include each door name and clear in the scouts' reports.", "west clear, north clear, east clear\n", "",
    "Parallel.map works concurrently but returns results in input order.",
    "Interpolate door in the block result, then add clear."]
]

course_ids = []
examples.each do |entry|
  course_ids << entry.fetch(0) if entry.fetch(0).start_with?("uni-")
end
course_csv = course_ids.join(",")

puts "version\t2"
if action == "catalog"
  if id != "" && id != "university"
    puts "error\tunknown catalog"
    exit 2
  end
  if id == "university" && workspace == ""
    puts "error\tworkspace path required"
    exit 2
  end
  completed = ""
  if id == "university"
    completed = LearnWorkspace.university_progress(workspace, course_csv)
    if completed.start_with?("error\t")
      puts completed
      exit 2
    end
  end
  examples.each do |entry|
    university = entry.fetch(0).start_with?("uni-")
    if (id == "university" && university) || (id == "" && !university)
      kind = entry.fetch(4)
      available = action_for(kind)
      puts "item\t" + entry.fetch(0) + "\t" + entry.fetch(2) + "\t" + kind
      puts "action\t" + entry.fetch(0) + "\t" + available.fetch(0) + "\t" + available.fetch(1)
      puts "category\t" + entry.fetch(0) + "\t" + entry.fetch(3)
      puts "lesson\t" + entry.fetch(0) + "\t" + entry.fetch(8) + "\t" + entry.fetch(9) if university
    end
  end
  puts progress_record(completed, course_ids) if id == "university"
  exit 0
end

file = ""
kind = ""
instruction = ""
expected = ""
plugin = ""
examples.each do |entry|
  if entry.fetch(0) == id
    file = entry.fetch(1)
    kind = entry.fetch(4)
    instruction = entry.fetch(5)
    expected = entry.fetch(6)
    plugin = entry.fetch(7)
  end
end
if file == ""
  puts "error\tunknown example"
  exit 2
end

if action == "select"
  puts "selected\t" + id
  exit 0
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
  if instruction != ""
    puts "instruction\t" + instruction
    puts "expected64\t" + LearnWorkspace.encode(expected)
  end
  exit 0
end

if action == "rust"
  if compiler == ""
    puts "error\tcompiler path required"
    exit 2
  end
  problem = LearnWorkspace.preview_input(payload)
  if problem != ""
    puts problem
    exit 2
  end
  preview = ProcessStream.command(compiler).arg("emit").arg("--pretty").arg("--line-map")
  preview = preview.arg("--test") if kind == "spec"
  if plugin != ""
    preview = preview.arg("--plugin").arg(root + "/examples/" + plugin)
  end
  child = preview.arg(payload).start
  LearnWorkspace.begin_job
  generated = ""
  line_map = ""
  emitted = false
  done = false
  until done
    message = child.poll
    if message.kind == "exit"
      emitted = message.exit_code == 0
      done = true
    elsif LearnWorkspace.preview_expired
      problem = "error\tRust preview timed out"
      done = true
    elsif message.kind == "line"
      if generated == "" && line_map == "" && message.text.start_with?("linemap\t")
        line_map = message.text.delete_prefix("linemap\t")
      else
        generated += message.text + "\n"
      end
      if LearnWorkspace.byte_count(generated) > 65536
        problem = "error\tGenerated Rust exceeds the 65536-byte preview limit"
        done = true
      end
    elsif message.kind == "pending"
      LearnWorkspace.job_tick
    else
      problem = "error\tRust preview compiler unavailable or interrupted"
      done = true
    end
  end
  child.close
  if problem != ""
    puts problem
    exit 2
  end
  if emitted && generated != ""
    puts "rust64\t" + LearnWorkspace.encode(generated)
    puts "linemap\t" + line_map if line_map != "" && LearnWorkspace.byte_count(line_map) <= 65536
  else
    generated = "No Rust was generated" if generated == ""
    puts "diagnostic64\t" + LearnWorkspace.encode(LearnWorkspace.preview_diagnostic(generated, payload, file))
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
if action != action_for(kind).fetch(0)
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
preflight_progress = ""
if id.start_with?("uni-")
  preflight_progress = LearnWorkspace.university_progress(workspace, course_csv)
  if preflight_progress.start_with?("error\t")
    puts preflight_progress
    exit 2
  end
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
command = command.arg(action == "run-specs" ? "test" : "run")
if action == "run-specs"
  command = command.arg("--format").arg("documentation")
end
if plugin != ""
  command = command.arg("--plugin").arg(root + "/examples/" + plugin)
end
command = command.arg(path)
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
  puts "expected64\t" + LearnWorkspace.encode(expected)
  puts "actual64\t" + LearnWorkspace.encode(actual)
  status = "failed" if status == "passed" && (actual != expected || truncated)
  if id.start_with?("uni-")
    completed = if status == "passed"
      LearnWorkspace.complete_university(workspace, id, course_csv)
    else
      LearnWorkspace.university_progress(workspace, course_csv)
    end
    if completed.start_with?("error\t")
      puts "output\tCannot save University progress: " + completed
      status = "failed"
      completed = preflight_progress
    end
    puts progress_record(completed, course_ids)
  end
end
puts "result\t#{status}\t#{exit_code}"
LearnWorkspace.finish_snapshot(workspace, path, status != "passed")
