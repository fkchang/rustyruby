require "open3"
require "json"
require "rbconfig"
require "tmpdir"
require "timeout"
require_relative "../../spec/verify_ratatui_tutorials"

module MassDeployChecks
  ROOT = File.expand_path("../..", __dir__)
  CLI = [RbConfig.ruby, File.join(ROOT, "bin/rustyrb")].freeze
  PLUGIN = File.join(ROOT, "experiments/mass_deploy/bindings/timed_batch.rb")
  SOURCE = File.join(ROOT, "experiments/mass_deploy/app.rb")

  def self.check(condition, message)
    raise message unless condition
  end

  def self.build(source, binary)
    command = [*CLI, "build", "--plugin", PLUGIN, source, "--out", binary]
    out, err, status = Timeout.timeout(240) { Open3.capture3(*command) }
    check(status.success?, "batch build failed: #{out}\n#{err}")
    binary
  end

  def self.with_session(binary, *args, manual: true)
    env = {"RUSTYRUBY_MANUAL_CLOCK" => manual ? "1" : nil}
    session = RatatuiTutorialChecks::Session.new(binary, *args, columns: 96, env: env)
    yield session
  ensure
    session&.close
  end

  def self.await(app, label, &block)
    app.await(label, seconds: 8, &block)
  end

  def self.advance(app, label, &block)
    previous = app.output.bytesize
    app.key(".")
    await(app, label) { |screen, raw| raw.bytesize > previous && block.call(screen) }
  end

  def self.row(screen, service)
    screen.lines.find { |line| line.include?(service) }
  end

  def self.row_status?(screen, service, status)
    row(screen, service)&.match?(/\b#{Regexp.escape(status)}\b/i)
  end

  def self.expect_row(screen, service, status, duration = nil)
    line = row(screen, service)
    check(line && line.match?(/\b#{Regexp.escape(status)}\b/i),
          "#{service} should be #{status}:\n#{screen}")
    check(line.include?(duration), "#{service} should show #{duration}: #{line}") if duration
  end

  def self.verify_interactions(binary)
    with_session(binary) do |app|
      initial = await(app, "confirmation") do |screen, _|
        screen.include?("Mass Deploy (TEST MODE)") && screen.include?("Deploy all services?") &&
          screen.include?("Labs deployed separately")
      end
      %w[admin billing-engine marketing].each { |name| expect_row(initial, name, "pending") }
      app.key("n")
      cancelled = await(app, "cancelled deployment") { |screen, _| screen.include?("Deployment cancelled") }
      %w[admin billing-engine marketing].each { |name| expect_row(cancelled, name, "pending") }
      app.key("q")
      app.finish
      check(app.status.success?, "cancelled app did not exit successfully: #{app.output.inspect}")
    end

    with_session(binary) do |app|
      await(app, "confirmation") { |screen, _| screen.include?("Deploy all services?") }
      app.key("y")
      started = await(app, "admin starts") do |screen, _|
        screen.include?("Deploying") && row_status?(screen, "admin", "deploying")
      end
      expect_row(started, "billing-engine", "pending")
      expect_row(started, "marketing", "pending")

      first = advance(app, "admin at one second") { |screen| row_status?(screen, "admin", "deploying") }
      expect_row(first, "billing-engine", "pending")
      expect_row(first, "marketing", "pending")

      parallel = advance(app, "parallel deployment starts") do |screen|
        row_status?(screen, "admin", "done") &&
          row_status?(screen, "billing-engine", "deploying") &&
          row_status?(screen, "marketing", "deploying")
      end
      expect_row(parallel, "admin", "done", "2.0s")
      2.times { |index| advance(app, "parallel second #{index + 1}") { |screen| screen.include?("Deploying") } }

      billing_done = advance(app, "billing finishes before marketing") do |screen|
        row_status?(screen, "billing-engine", "done") &&
          row_status?(screen, "marketing", "deploying")
      end
      expect_row(billing_done, "billing-engine", "done", "3.0s")
      expect_row(billing_done, "marketing", "deploying")

      completed = advance(app, "deployment completes") do |screen|
        screen.include?("Deployment complete") && row_status?(screen, "marketing", "done")
      end
      expect_row(completed, "admin", "done", "2.0s")
      expect_row(completed, "billing-engine", "done", "3.0s")
      expect_row(completed, "marketing", "done", "4.0s")
      app.key("q")
      app.finish
      check(app.status.success?, "completed app did not exit successfully: #{app.output.inspect}")
    end
  end

  def self.verify_candidates(binary)
    with_session(binary, "--test", "billing-engine", "admin") do |app|
      screen = await(app, "filtered batch") { |frame, _| frame.include?("Deploy all services?") }
      check(!screen.include?("marketing"), "unselected system was displayed")
      app.key("y")
      screen = await(app, "filtered batch started") { |frame, _| row_status?(frame, "admin", "deploying") }
      expect_row(screen, "billing-engine", "pending")
      app.key("q")
      app.finish
      check(app.status.success?, "filtered batch failed")
    end
    _, err, status = Open3.capture3(binary, "--test", "absent")
    check(!status.success? && err.include?("unknown candidate"), "bad candidate was accepted")
  end

  def self.verify_replay(binary, dir)
    path = File.join(ROOT, "experiments/mass_deploy/admin-replay.jsonl")
    events = File.readlines(path).map { |line| JSON.parse(line) }
    [0, 7].each do |status|
      if status != 0
        events[-2]["text"] = "admin FAILED: fixture rollout timeout"
        events.last["status"] = status
        path = File.join(dir, "failed.jsonl")
        File.write(path, events.map(&:to_json).join("\n") + "\n")
      end
      with_session(binary, "--replay", path) do |app|
        initial = await(app, "replay confirmation") { |screen, _| screen.include?("Recorded output") }
        expect_row(initial, "admin", "pending")
        check(!initial.include?("marketing"), "replay included an unrecorded system")
        app.key("y")
        await(app, "recorded start") { |screen, _| row_status?(screen, "admin", "deploying") }
        advance(app, "admin migration log") { |screen| screen.include?("Creating migration job for admin at version example-release") }
        app.key("\e[F") # End
        message = status.zero? ? "Deployment complete" : "Deployment failed (exit 7)"
        final = await(app, "replay outcome") { |screen, _| screen.include?(message) }
        expect_row(final, "admin", status.zero? ? "done" : "failed", "5.0s")
        check(final.include?("Waiting for rollout of admin-worker-7"), "missing last rollout")
        check(!final.include?("Creating migration job"), "log tail did not scroll")
        app.key("q")
        app.finish
        check(app.status.success?, "replay viewer failed")
      end
    end
    File.write(path, events[0...-1].map(&:to_json).join("\n"))
    _, err, status = Open3.capture3(binary, "--replay", path)
    check(!status.success? && err.include?("missing final exit"), "truncated replay was accepted")
  end

  def self.verify_source_edit(dir)
    source = File.read(SOURCE, encoding: "UTF-8")
    check(source.include?("seconds: 2"), "admin duration missing in Ruby source")
    edited = File.join(dir, "edited.rb")
    File.write(edited, source.sub("seconds: 2", "seconds: 1"))
    binary = build(edited, File.join(dir, "edited"))
    with_session(binary) do |app|
      await(app, "edited confirmation") { |screen, _| screen.include?("Deploy all services?") }
      app.key("y")
      await(app, "edited admin starts") { |screen, _| row_status?(screen, "admin", "deploying") }
      parallel = advance(app, "edited admin finishes in one second") do |screen|
        row_status?(screen, "admin", "done") &&
          row_status?(screen, "billing-engine", "deploying")
      end
      expect_row(parallel, "admin", "done", "1.0s")
      app.key("q")
      app.finish
      check(app.status.success?, "edited app did not exit successfully: #{app.output.inspect}")
    end
  end

  def self.verify_automatic_clock(binary)
    with_session(binary, manual: false) do |app|
      await(app, "automatic-clock confirmation") { |screen, _| screen.include?("Deploy all services?") }
      app.key("y")
      await(app, "automatic-clock admin starts") do |screen, _|
        row(screen, "admin")&.match?(/Deploying/i)
      end
      completed = app.await("automatic-clock completion", seconds: 12) do |screen, _|
        screen.include?("Deployment complete") && row(screen, "marketing")&.match?(/Done/i)
      end
      expect_row(completed, "admin", "done", "2.0s")
      expect_row(completed, "billing-engine", "done", "3.0s")
      expect_row(completed, "marketing", "done", "4.0s")
      app.key("q")
      app.finish
      check(app.status.success?, "automatic-clock app did not exit successfully: #{app.output.inspect}")
    end
  end

  def self.verify
    Dir.mktmpdir("rustyruby-mass-deploy-") do |dir|
      binary = build(SOURCE, File.join(dir, "mass-deploy"))
      verify_interactions(binary)
      verify_candidates(binary)
      verify_replay(binary, dir)
      verify_source_edit(dir)
      verify_automatic_clock(binary)
    end
    puts "Mass Deploy PTY verification passed."
  end
end

MassDeployChecks.verify if $PROGRAM_NAME == __FILE__
