require "json"
require "fileutils"
require "open3"
require "tempfile"
require_relative "../../spec/verify_ratatui_tutorials"

binary = ENV.fetch("R2R_MASS_DEPLOY_BINARY")
fixture = File.join(__dir__, "admin-replay.jsonl")
frames = ENV.fetch("R2R_MASS_DEPLOY_FRAMES", "/tmp")
FileUtils.mkdir_p(frames)

def check_screen(screen, text)
  raise "Expected #{text.inspect} in screen:\n#{screen}" unless screen.include?(text)
end

def session(binary, *args, rows: 30, columns: 100)
  app = RatatuiTutorialChecks::Session.new(binary, *args, rows: rows, columns: columns)
  yield app
ensure
  app&.close
end

stdout, stderr, status = Open3.capture3(binary)
raise "CLI accepted no mode" if status.success? || !(stdout + stderr).include?("Usage: mass-deploy-tui")
["--live", "--record", "--test --record"].each do |argument|
  output, errors, status = Open3.capture3(binary, *argument.split(" "))
  raise "CLI accepted #{argument}" if status.success? || !(output + errors).include?("Usage: mass-deploy-tui")
end

session(binary, "--test") do |app|
  confirm = app.await("test confirm") { |screen, _| screen.include?("Deploy these systems to PRODUCTION?") }
  check_screen(confirm, "Deployed elsewhere: labs (deployed separately)")
  File.write(File.join(frames, "test-confirm.txt"), confirm)
  app.resize(32, 105)
  app.await("resized test confirm") { |screen, _| screen.lines.first.length >= 105 }
  app.key("n")
  cancelled = app.await("cancelled") { |screen, _| screen.include?("Deploy cancelled") }
  check_screen(cancelled, "pending")
  File.write(File.join(frames, "test-cancelled.txt"), cancelled)
  app.key("q")
  app.finish
  raise "cancel exit was not zero" unless app.status.success?
end

session(binary, "--test") do |app|
  app.await("test confirm") { |screen, _| screen.include?("Deploy these systems to PRODUCTION?") }
  app.key("y")
  admin = app.await("admin alone") do |screen, _|
    screen.match?(/admin\s+deploying/) && screen.match?(/billing-engine\s+pending/)
  end
  File.write(File.join(frames, "test-admin.txt"), admin)
  rest = app.await("rest together", seconds: 4) do |screen, _|
    screen.match?(/admin\s+done/) && screen.match?(/billing-engine\s+deploying/)
  end
  File.write(File.join(frames, "test-rest.txt"), rest)
  done = app.await("test done", seconds: 6) { |screen, _| screen.include?("All systems deployed (simulated)") }
  raise "missing two-decimal duration" unless done.match?(/billing-engine\s+done\s+3\.\d\ds/)
  File.write(File.join(frames, "test-done.txt"), done)
  app.key("q")
  app.finish
  raise "test mode exit was not zero" unless app.status.success?
end

session(binary, "--replay", fixture) do |app|
  app.await("replay confirm") { |screen, _| screen.include?("Deploy these systems to PRODUCTION?") }
  app.key("y")
  running = app.await("timed replay output", seconds: 3) do |screen, _|
    screen.include?("Creating migration job for admin")
  end
  File.write(File.join(frames, "replay-running.txt"), running)
  done = app.await("replay done", seconds: 8) { |screen, _| screen.include?("All systems deployed") }
  check_screen(done, "admin deployed in 5.0 seconds")
  check_screen(done, "5.00s")
  heading = done.lines.index { |line| line.include?("Live output (last 12 lines)") }
  tail = done.lines.drop(heading + 1).first(12)
  raise "replay did not show 12 output lines" unless tail.length == 12 && tail.all? { |line| line.start_with?("│") && line.length > 2 }
  File.write(File.join(frames, "replay-done.txt"), done)
  app.key("q")
  app.finish
  raise "replay exit was not zero" unless app.status.success?
end

def recording(records)
  Tempfile.create(["mass-deploy", ".jsonl"]) do |file|
    records.each { |record| file.puts(JSON.generate(record)) }
    file.flush
    yield file.path
  end
end

header = {type: "header", version: 1, systems: ["admin", "billing-engine"]}
recording([header,
  {type: "line", at_ms: 0, text: "deploying admin"},
  {type: "line", at_ms: 10, text: "deploying billing-engine"},
  {type: "line", at_ms: 10, text: "admin deployed in 0.01 seconds"},
  {type: "line", at_ms: 10, text: "billing-engine deployed in 0.01 seconds"},
  {type: "exit", at_ms: 20, status: 0}]) do |file|
  session(binary, "--replay", file) do |app|
    app.await("multi confirm") { |screen, _| screen.include?("Deploy these systems to PRODUCTION?") }
    app.key("y")
    done = app.await("multi done") { |screen, _| screen.include?("All systems deployed") }
    lines = done.lines
    earlier = lines.index { |line| line.include?("deploying billing-engine") }
    later = lines.index { |line| line.include?("admin deployed in 0.01 seconds") }
    raise "equal-time replay order changed" unless earlier && later && earlier < later
    File.write(File.join(frames, "replay-multi-done.txt"), done)
    app.key("q")
    app.finish
    raise "multi-service replay exit was not zero" unless app.status.success?
  end
end

recording([{type: "header", version: 1, systems: ["admin"]},
  {type: "line", at_ms: 0, text: "unknown deployed in 1 seconds"},
  {type: "line", at_ms: 0, text: "admin deployed in garbage seconds"},
  {type: "line", at_ms: 0, text: "admin deployed in  -1 seconds"},
  {type: "line", at_ms: 0, text: "admin deployed in 1. 5 seconds"},
  {type: "exit", at_ms: 1, status: 0}]) do |file|
  session(binary, "--replay", file) do |app|
    app.await("bad marker confirm") { |screen, _| screen.include?("Deploy these systems to PRODUCTION?") }
    app.key("y")
    failed = app.await("bad marker failure") { |screen, _| screen.include?("Phase: failed") }
    check_screen(failed, "admin                     failed")
    check_screen(failed, "admin deployed in garbage seconds")
    check_screen(failed, "admin deployed in  -1 seconds")
    check_screen(failed, "admin deployed in 1. 5 seconds")
    app.key("q")
    app.finish
    raise "bad marker became success" if app.status.success?
  end
end

many_lines = [header, {type: "line", at_ms: 0, text: "deploying admin"}]
15.times { |index| many_lines << {type: "line", at_ms: 0, text: "output #{index}"} }
many_lines << {type: "line", at_ms: 0, text: "admin deployed in 0.00 seconds"}
many_lines << {type: "line", at_ms: 1, text: "billing-engine deployed in 0.00 seconds"}
many_lines << {type: "exit", at_ms: 2, status: 0}
recording(many_lines) do |file|
  session(binary, "--replay", file, rows: 24, columns: 80) do |app|
    app.await("small confirm") { |screen, _| screen.include?("Deploy these systems to PRODUCTION?") }
    app.key("y")
    done = app.await("small done") { |screen, _| screen.include?("All systems deployed") }
    check_screen(done, "billing-engine deployed in 0.00 seconds")
    File.write(File.join(frames, "replay-small-tail.txt"), done)
    app.key("q")
    app.finish
    raise "small terminal replay failed" unless app.status.success?
  end
end

recording([header,
  {type: "line", at_ms: 0, text: "deploying admin"},
  {type: "line", at_ms: 10, text: "admin FAILED: rejected"},
  {type: "exit", at_ms: 20, status: 1}]) do |file|
  session(binary, "--replay", file) do |app|
    app.await("failure confirm") { |screen, _| screen.include?("Deploy these systems to PRODUCTION?") }
    app.key("y")
    failed = app.await("recorded failure") { |screen, _| screen.include?("Deploy failed (exit status 1)") }
    check_screen(failed, "admin FAILED: rejected")
    File.write(File.join(frames, "replay-failed.txt"), failed)
    app.key("q")
    app.finish
    raise "recorded failure exited zero" if app.status.success?
  end
end

# Replay the real production traces without waiting minutes in the verifier.
# Only temporary copies are accelerated; event ordering and markers are intact.
{"auth-failure" => "Deploy failed (exit status 1)",
 "successful-retry" => "All systems deployed"}.each do |name, outcome|
  source = File.join(__dir__, "recordings/2026-12-23/#{name}.jsonl")
  events = File.readlines(source).map { |line| JSON.parse(line) }
  events.each { |event| event["at_ms"] /= 100 if event.key?("at_ms") }
  recording(events) do |file|
    session(binary, "--replay", file) do |app|
      app.await("production #{name} confirm") { |screen, _| screen.include?("Deploy these systems to PRODUCTION?") }
      app.key("y")
      final = app.await("production #{name} outcome", seconds: 6) { |screen, _| screen.include?(outcome) }
      if name == "successful-retry"
        check_screen(final, "147.90s")
        check_screen(final, "81.49s")
        check_screen(final, "59.20s")
        check_screen(final, "76.32s")
      else
        check_screen(final, "admin FAILED: Kubernetes authentication error")
        check_screen(final, "admin failed - skipping: worker-a, worker-b, worker-c")
      end
      File.write(File.join(frames, "production-#{name}.txt"), final)
      app.key("q")
      app.finish
      raise "production #{name} exit mismatch" unless app.status.success? == (name == "successful-retry")
    end
  end
end

recording([header, {type: "line", at_ms: 0, text: "deploying admin"}]) do |file|
  out, err, status = Open3.capture3(binary, "--replay", file)
  raise "truncated replay did not fail" if status.success? || !(out + err).include?("without an exit event")
end

[
  [{type: "header", version: 2, systems: ["admin"]}, {type: "exit", at_ms: 0, status: 0}],
  [header, {type: "line", at_ms: -1, text: "x"}, {type: "exit", at_ms: 0, status: 0}],
  [header, {type: "exit", at_ms: 0, status: 256}],
  [header, {type: "exit", at_ms: 0, status: 0}, {type: "line", at_ms: 1, text: "late"}]
].each do |records|
  recording(records) do |file|
    out, err, status = Open3.capture3(binary, "--replay", file)
    raise "invalid replay entered terminal or exited zero" if status.success? || (out + err).include?("\e[?1049h")
  end
end

Tempfile.create(["invalid-json", ".jsonl"]) do |file|
  file.write("{bad json}\n")
  file.flush
  out, err, status = Open3.capture3(binary, "--replay", file.path)
  raise "invalid JSON entered terminal or exited zero" if status.success? || (out + err).include?("\e[?1049h")
end

session(binary, "--test") do |app|
  app.await("ctrl-c confirm") { |screen, _| screen.include?("Deploy these systems to PRODUCTION?") }
  app.key("\x03")
  app.finish
  raise "Ctrl+C did not restore terminal" unless app.status.success?
end

puts "Offline mass-deploy PTY verification passed; frames: #{frames}"
