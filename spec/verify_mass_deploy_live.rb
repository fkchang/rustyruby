require "fileutils"
require "json"
require "open3"
require "rbconfig"
require "tmpdir"
require_relative "verify_ratatui_tutorials"

binary = ENV.fetch("R2R_MASS_DEPLOY_BINARY")
bridge = ENV.fetch("R2R_MASS_DEPLOY_BRIDGE")
frames = ENV.fetch("R2R_MASS_DEPLOY_FRAMES", "/tmp")
fixture = File.expand_path("../examples/mass_deploy/test/fixtures/live_repo", __dir__)
FileUtils.mkdir_p(frames)

def check(condition, message)
  raise message unless condition
end
def receipts(path)
  return [] unless File.exist?(path)
  File.readlines(path).map { |line| JSON.parse(line) }
end
def count_receipts(path, kind)
  receipts(path).count { |row| row.fetch("kind") == kind }
end
def wait_for_gone(path)
  pid = Integer(File.read(path))
  deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 3
  loop do
    begin
      Process.kill(0, pid)
      raise "fake grandchild survived" if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
      sleep 0.01
    rescue Errno::ESRCH
      return
    end
  end
end
def with_fake(binary, bridge, fixture, discovery: "normal", runner: "success",
              rows: 30, columns: 100, note: "")
  Dir.mktmpdir("mass-deploy-live-") do |repo|
    FileUtils.cp_r(File.join(fixture, "."), repo)
    File.chmod(0o755, File.join(repo, "bin/bundle"))
    receipt = File.join(repo, "receipt.jsonl")
    preload_marker = File.join(repo, "preload-used")
    preload = File.join(repo, "preload.rb")
    File.write(preload, "File.write(#{preload_marker.inspect}, 'used')\n")
    environment = {
      "PATH" => "#{repo}/bin:#{File.dirname(RbConfig.ruby)}:#{ENV.fetch('PATH')}",
      "FAKE_RECEIPT" => receipt, "FAKE_DISCOVERY_MODE" => discovery,
      "FAKE_RUNNER_MODE" => runner, "FAKE_NOTE_MODE" => note,
      "FAKE_CHILD_PID" => File.join(repo, "grandchild.pid"),
      "BUNDLE_GEMFILE" => File.join(repo, "foreign-Gemfile"),
      "RUBYOPT" => "-r#{preload}", "JIRA_TOKEN" => "fixture-present"
    }
    app = RatatuiTutorialChecks::Session.new(binary, "--live", repo, bridge,
      rows: rows, columns: columns, env: environment)
    yield app, repo, receipt, preload_marker
  ensure
    app&.close
  end
end
def confirm(app)
  app.await("live confirm") { |screen, _| screen.include?("Deploy these systems to PRODUCTION?") }
end
def start(app)
  confirm(app)
  sleep 0.12
  app.key("y")
end
with_fake(binary, bridge, fixture, rows: 24, columns: 80, note: "long") do |app, _repo, receipt, _preload|
  selected = confirm(app)
  check(selected.include?("mystery") && selected.include?("Deploy these systems to PRODUCTION? y/n"),
    "long canonical warning or prompt clipped at 80x24")
  File.write(File.join(frames, "live-confirm-long-note.txt"), selected)
  app.key("n")
  app.await("long note cancelled") { |screen, _| screen.include?("Deploy cancelled before launch") }
  app.key("q")
  app.finish
  check(app.status.success? && count_receipts(receipt, "runner") == 0, "long note cancellation launched runner")
end
with_fake(binary, bridge, fixture, discovery: "delayed") do |app, repo, receipt, preload|
  app.await("discovering") { |screen, _| screen.include?("Discovering deploy candidates") }
  app.key("y")
  selected = confirm(app)
  check(selected.include?("admin") && selected.include?("billing-engine") &&
    selected.include?("Deployed elsewhere: labs") && selected.include?("mystery"), "candidate review missing")
  File.write(File.join(frames, "live-confirm.txt"), selected)
  sleep 0.15
  check(count_receipts(receipt, "runner") == 0, "type-ahead y launched runner")
  app.key("y")
  done = app.await("live success") { |screen, _| screen.include?("All selected systems deployed") }
  check(done.include?("billing worker stderr") && done.include?("final output without newline"), "merged output missing")
  File.write(File.join(frames, "live-done.txt"), done)
  app.key("q")
  app.finish
  check(app.status.success?, "successful fake runner exited nonzero")
  rows = receipts(receipt)
  check(rows.count { |row| row.fetch("kind") == "discovery" } == 1, "discovery count")
  check(rows.count { |row| row.fetch("kind") == "bundle" } == 1, "bundle count")
  runner_rows = rows.select { |row| row.fetch("kind") == "runner" }
  check(runner_rows.length == 1, "runner launched more than once")
  runner_row = runner_rows.first
  check(runner_row.fetch("argv") == ["--systems", "admin,billing-engine", "--cms-skipped",
    "--also-say", "Deployed elsewhere: labs. Unrecognized, not deployed: mystery"], "runner argv")
  check(runner_row.fetch("cwd") == File.realpath(repo), "runner cwd")
  check(runner_row.fetch("bundle_gemfile") == File.join(repo, "Gemfile"), "runner Gemfile")
  check(!runner_row.fetch("rubyopt_present") && runner_row.fetch("token_present"), "runner env presence")
  check(!File.exist?(preload), "foreign RUBYOPT executed before bridge")
end
with_fake(binary, bridge, fixture, discovery: "multi", runner: "interleaved") do |app, _repo, receipt, _preload|
  start(app)
  done = app.await("interleaved workers") { |screen, _| screen.include?("All selected systems deployed") }
  check(done.match?(/worker-x\s+done/) && done.include?("worker-x stderr step"),
    "parallel worker output/status missing")
  order = done.lines
  billing_start = order.index { |line| line.include?("deploying billing-engine") }
  worker_start = order.index { |line| line.include?("deploying worker-x") }
  worker_done = order.index { |line| line.include?("worker-x deployed") }
  billing_done = order.index { |line| line.include?("billing-engine deployed") }
  check(billing_start && worker_start && worker_done && billing_done &&
    billing_start < worker_start && worker_start < worker_done && worker_done < billing_done,
    "interleaved output order changed")
  File.write(File.join(frames, "live-interleaved.txt"), done)
  app.key("q")
  app.finish
  check(app.status.success? && count_receipts(receipt, "runner") == 1, "interleaved runner count")
end
with_fake(binary, bridge, fixture) do |app, _repo, receipt, _preload|
  confirm(app)
  app.key("n")
  cancelled = app.await("cancelled") { |screen, _| screen.include?("Deploy cancelled before launch") }
  File.write(File.join(frames, "live-cancelled.txt"), cancelled)
  app.key("q")
  app.finish
  check(app.status.success? && count_receipts(receipt, "runner") == 0, "n launched runner")
end

with_fake(binary, bridge, fixture, discovery: "delayed") do |app, _repo, receipt, _preload|
  app.await("discovering") { |screen, _| screen.include?("Discovering deploy candidates") }
  app.key("q")
  app.finish
  check(app.status.success? && count_receipts(receipt, "runner") == 0, "q during discovery launched runner")
end

with_fake(binary, bridge, fixture, rows: 4, columns: 30) do |app, _repo, receipt, _preload|
  app.await("tiny resize prompt") { |screen, _| screen.include?("Resize terminal") }
  app.key("y")
  app.resize(30, 100)
  confirm(app)
  sleep 0.15
  check(count_receipts(receipt, "runner") == 0, "tiny queued y launched runner")
  app.key("y")
  app.await("resized success") { |screen, _| screen.include?("All selected systems deployed") }
  app.key("q")
  app.finish
  check(app.status.success?, "resized confirmation failed")
end

%w[failed stderr malformed silent].each do |mode|
  with_fake(binary, bridge, fixture, discovery: mode) do |app, _repo, receipt, _preload|
    failed = app.await("discovery #{mode} failure") { |screen, _| screen.include?("Phase: failed") }
    check(!failed.include?("raw Jira debug"), "raw discovery output leaked")
    app.key("q")
    app.finish
    check(!app.status.success? && count_receipts(receipt, "runner") == 0, "failed discovery launched runner")
  end
end

with_fake(binary, bridge, fixture, discovery: "remove_runner") do |app, _repo, receipt, _preload|
  start(app)
  failed = app.await("missing runner failure") { |screen, _| screen.include?("Phase: failed") }
  check(failed.include?("not started"), "missing runner fabricated completion")
  app.key("q")
  app.finish
  check(!app.status.success? && count_receipts(receipt, "runner") == 0, "missing runner executed")
end

with_fake(binary, bridge, fixture, discovery: "empty") do |app, _repo, receipt, _preload|
  empty = app.await("valid empty") { |screen, _| screen.include?("Nothing to deploy") }
  check(!empty.include?("Deploy these systems to PRODUCTION?"), "empty candidates were confirmable")
  app.key("y")
  app.key("q")
  app.finish
  check(app.status.success? && count_receipts(receipt, "runner") == 0, "empty discovery launched runner")
end

{"admin_failure" => ["admin                     failed", "billing-engine            not started"],
 "nonzero_after_done" => ["admin                     done", "billing-engine            done"],
 "missing_marker" => ["admin                     done", "billing-engine            not started"],
 "held_pipe" => ["admin                     unknown", "billing-engine            not started"],
 "signal" => ["admin                     not started", "billing-engine            not started"]}.each do |mode, rows|
  with_fake(binary, bridge, fixture, runner: mode) do |app, _repo, receipt, _preload|
    start(app)
    failed = app.await("runner #{mode} failure", seconds: 8) { |screen, _| screen.include?("Phase: failed") }
    rows.each { |row| check(failed.include?(row), "#{mode} status missing #{row}") }
    check(!failed.include?("All selected systems deployed"), "#{mode} reported success")
    File.write(File.join(frames, "live-#{mode}.txt"), failed)
    app.key("q")
    app.finish
    check(!app.status.success? && count_receipts(receipt, "runner") == 1,
      "#{mode} exit/launch: status=#{app.status.exitstatus}, runner_count=#{count_receipts(receipt, 'runner')}")
  end
end

with_fake(binary, bridge, fixture, runner: "large") do |app, _repo, receipt, _preload|
  start(app)
  app.resize(32, 105)
  done = app.await("large output done", seconds: 12) { |screen, _| screen.include?("All selected systems deployed") }
  check(done.include?("output 1999") && done.include?("billing-engine deployed"), "large output tail missing newest")
  File.write(File.join(frames, "live-large.txt"), done)
  app.key("q")
  app.finish
  check(app.status.success? && count_receipts(receipt, "runner") == 1, "large output exit")
end

with_fake(binary, bridge, fixture, runner: "tree") do |app, repo, receipt, _preload|
  start(app)
  running = app.await("live tree ready") { |screen, _| screen.include?("ready") && screen.include?("q disabled") }
  app.key("q")
  sleep 0.15
  Process.kill(0, app.instance_variable_get(:@pid))
  still_running = app.await("q guarded") { |screen, _| screen.include?("Phase: deploying") }
  check(still_running.include?("q disabled"), "q dropped live runner")
  app.key("\x03")
  interrupted = app.await("intentional interrupt") { |screen, _| screen.include?("Phase: interrupted") }
  check(interrupted.include?("external operations may continue") &&
    interrupted.include?("admin                     unknown") &&
    interrupted.include?("billing-engine            not started"), "interrupt status")
  File.write(File.join(frames, "live-interrupted.txt"), interrupted)
  app.key("q")
  app.finish
  check(!app.status.success? && count_receipts(receipt, "runner") == 1, "interrupt exit/launch")
  wait_for_gone(File.join(repo, "grandchild.pid"))
end

Dir.mktmpdir("mass-deploy-invalid-bridge-") do |directory|
  FileUtils.cp_r(File.join(fixture, "."), directory)
  malformed_bridge = File.join(directory, "malformed_bridge.rb")
  File.write(malformed_bridge, "puts '{bad json}'\n")
  environment = {"PATH" => "#{File.dirname(RbConfig.ruby)}:#{ENV.fetch('PATH')}"}
  app = RatatuiTutorialChecks::Session.new(binary, "--live", directory, malformed_bridge,
    rows: 30, columns: 100, env: environment)
  app.finish
  check(!app.status.success? && app.output.include?("invalid JSON"), "malformed envelope was not visible failure")
ensure
  app&.close
end

Dir.mktmpdir("mass-deploy-bad-schema-") do |directory|
  FileUtils.cp_r(File.join(fixture, "."), directory)
  bad_bridge = File.join(directory, "bad_schema_bridge.rb")
  File.write(bad_bridge, <<~RUBY)
    require "json"
    puts JSON.generate(type: "discovery", version: 2, title: "12/8/2026 admin deploy",
      systems: ["admin"], elsewhere_note: nil, unrecognized_note: nil,
      spoken_note: nil, cms_skipped: false)
  RUBY
  environment = {"PATH" => "#{File.dirname(RbConfig.ruby)}:#{ENV.fetch('PATH')}"}
  app = RatatuiTutorialChecks::Session.new(binary, "--live", directory, bad_bridge,
    rows: 30, columns: 100, env: environment)
  failed = app.await("bad schema failure") { |screen, _| screen.include?("Invalid candidate envelope") }
  File.write(File.join(frames, "live-bad-schema.txt"), failed)
  app.key("q")
  app.finish
  check(!app.status.success?, "bad schema became success")
ensure
  app&.close
end

Dir.mktmpdir("mass-deploy-relocated-") do |directory|
  repo = File.join(directory, "fake-original")
  bundle = File.join(directory, "bundle")
  FileUtils.mkdir_p(repo)
  FileUtils.mkdir_p(bundle)
  FileUtils.cp_r(File.join(fixture, "."), repo)
  File.chmod(0o755, File.join(repo, "bin/bundle"))
  FileUtils.cp(binary, File.join(bundle, "mass_deploy_tui"))
  FileUtils.cp(bridge, File.join(bundle, "live_bridge.rb"))
  launcher = File.join(bundle, "mass-deploy")
  FileUtils.cp(File.expand_path("../examples/mass_deploy/launch", __dir__), launcher)
  File.chmod(0o755, launcher)
  receipt = File.join(repo, "receipt.jsonl")
  environment = {"PATH" => "#{repo}/bin:#{File.dirname(RbConfig.ruby)}:#{ENV.fetch('PATH')}",
    "FAKE_RECEIPT" => receipt, "JIRA_TOKEN" => "fixture-present"}
  Dir.chdir(directory) do
    app = RatatuiTutorialChecks::Session.new(launcher, "--live", "fake-original",
      rows: 30, columns: 100, env: environment)
    start(app)
    app.await("relocated live success") { |screen, _| screen.include?("All selected systems deployed") }
    app.key("q")
    app.finish
    check(app.status.success? && count_receipts(receipt, "runner") == 1,
      "relocated launcher failed with relative repo")
  ensure
    app&.close
  end
end

puts "Live fake-repo PTY verification passed; frames: #{frames}"
