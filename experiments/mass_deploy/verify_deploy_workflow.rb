require "fileutils"
require "open3"
require "rbconfig"
require "tmpdir"

module DeployWorkflowChecks
  ROOT = File.expand_path("../..", __dir__)
  EXAMPLE = File.join(ROOT, "experiments/mass_deploy")
  RUBY = RbConfig.ruby

  def self.build(source, binary)
    out, err, status = Open3.capture3(RUBY, File.join(ROOT, "bin/rustyrb"), "build", source, "--out", binary, "--force")
    raise "workflow build failed: #{out}#{err}" unless status.success?
    binary
  end

  def self.compare(source, binary, args, input:, code:, env: {})
    { "CRuby" => [RUBY, source], "generated Rust" => [binary] }.map do |runtime, command|
      out, err, status = Open3.capture3(env, *command, *args, stdin_data: input, chdir: ROOT)
      raise "#{runtime} exited #{status.exitstatus}, expected #{code}: #{err}\n#{out}" unless status.exitstatus == code
      yield(out, runtime) if block_given?
      out
    end
  end

  def self.check_admin_barrier(out, runtime)
    lines = out.lines.map(&:chomp)
    peers = %w[billing marketing]
    required = ["Finished admin"] + peers.flat_map { |name| ["Starting #{name}", "Finished #{name}"] }
    missing = required - lines
    raise "#{runtime} missing lines #{missing.inspect} in stdout #{out.inspect}" unless missing.empty?

    peers.each do |name|
      next if lines.index("Finished admin") < lines.index("Starting #{name}")
      raise "#{runtime} started #{name} before admin finished in stdout #{out.inspect}"
    end
  end

  # Workers must meet at a barrier before either can finish. A serial
  # implementation times out and fails, regardless of machine speed.
  FIXTURE_RUNNER = <<~'SCRIPT'
    #!/usr/bin/env ruby
    require "fileutils"
    dir = ENV.fetch("WORKFLOW_TRACE")
    command, _, name = ARGV
    if command == "systems"
      FileUtils.rm_f(Dir[File.join(dir, "*.started")])
      puts ENV.fetch("CANDIDATES").split(",")
      exit
    end
    File.write(File.join(dir, "#{name}.started"), "")
    peers = ENV.fetch("PEERS", "").split(",")
    if peers.include?(name)
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 5
      until peers.all? { |s| File.exist?(File.join(dir, "#{s}.started")) }
        abort "parallel workers did not overlap" if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
        sleep 0.01
      end
    end
    exit(name == ENV["FAIL"] ? 7 : 0)
  SCRIPT

  def self.verify
    Dir.mktmpdir("deploy-workflow") do |dir|
      source = File.join(dir, "workflow.rb")
      FileUtils.cp([File.join(EXAMPLE, "workflow.rb"), File.join(EXAMPLE, "deployments.rb")], dir)
      original = File.read(source)
      binary = build(source, File.join(dir, "workflow"))
      args = [File.join(EXAMPLE, "admin-replay.jsonl"), File.join(EXAMPLE, "replay_runner")]
      outputs = compare(source, binary, args, input: "y\n", code: 0)
      raise "admin replay diverged" unless outputs.uniq.one? && outputs.first.include?("Creating migration job for admin at version example-release") && outputs.first.end_with?("Finished admin\n")

      runner = File.join(dir, "runner")
      File.write(runner, FIXTURE_RUNNER)
      File.chmod(0o755, runner)
      args = ["fixture", runner]
      env = {"WORKFLOW_TRACE" => dir, "CANDIDATES" => "billing,admin,marketing", "PEERS" => "billing,marketing"}
      compare(source, binary, args, input: "y\n", code: 0, env: env) do |out, runtime|
        check_admin_barrier(out, runtime)
      end
      compare(source, binary, args, input: "n\n", code: 0, env: env) { |out| raise "started on cancel" if out.include?("Starting") }
      compare(source, binary, args, input: "y\n", code: 1, env: env.merge("FAIL" => "admin")) do |out|
        raise "launched past failed admin" unless out.end_with?("Failed admin\n") && out.scan(/^Starting /).one?
      end
      compare(source, binary, args, input: "y\n", code: 1, env: env.merge("FAIL" => "marketing", "CANDIDATES" => "marketing,billing")) do |out|
        raise "wrong peer outcome" unless out.include?("Failed marketing") && out.include?("Finished billing") && !out.include?("Starting admin")
      end
      File.write(source, original.sub('first = "admin"', 'first = "billing"'))
      build(source, binary)
      compare(source, binary, args, input: "y\n", code: 0, env: env.merge("PEERS" => "admin,marketing")) do |out|
        raise "priority edit did not propagate" unless out.match?(/Finished billing.*Starting admin/m) && out.match?(/Finished billing.*Starting marketing/m)
      end
      continue_policy = original.sub("  if systems.include?", "  first_ok = true\n  if systems.include?")
                                .sub("return false unless deploy", "first_ok = deploy")
                                .sub("results.all?", "results.all? && first_ok")
      File.write(source, continue_policy)
      build(source, binary)
      compare(source, binary, args, input: "y\n", code: 1, env: env.merge("FAIL" => "admin")) do |out|
        raise "policy edit did not propagate" unless out.match?(/Failed admin.*Finished billing/m) && out.include?("Finished marketing")
      end
    end
    puts "Deploy workflow matched CRuby on admin replay, concurrency, cancellation, failures, and both Ruby policy edits."
  end
end

DeployWorkflowChecks.verify if $PROGRAM_NAME == __FILE__
