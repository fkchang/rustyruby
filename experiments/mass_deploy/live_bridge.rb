#!/usr/bin/env ruby
require "json"
require "open3"
require "rbconfig"

def discover(repo)
  command = File.join(repo, "bin/deploy_string")
  abort "Candidate discovery unavailable" unless File.file?(command)

  output, _error, status = Open3.capture3({"BUNDLE_GEMFILE" => nil, "RUBYOPT" => nil},
    RbConfig.ruby, command, chdir: repo)
  abort "Candidate discovery failed (exit status #{status.exitstatus || "signal"})" unless status.success?

  title = output.lines.map(&:strip).reject(&:empty?).last
  abort "Candidate discovery returned no valid deploy title" unless title &&
    title.match?(%r{\A\d{1,2}/\d{1,2}/\d{4} [^\r\n]* deploy\z})

  require File.join(repo, "lib/system_list")
  classified = SystemList.classify(title)
  puts JSON.generate({
    type: "discovery", version: 1, title: title, systems: classified.deploy,
    elsewhere_note: classified.elsewhere_note,
    unrecognized_note: classified.unrecognized_note,
    spoken_note: classified.spoken_note,
    cms_skipped: SystemList.cms_skipped?(title)
  })
rescue SystemCallError => error
  abort "Candidate discovery unavailable (#{error.class})"
end

def run_deploy(repo, cms_skipped, spoken_note, systems)
  abort "No selected systems" if systems.empty? || systems.any?(&:empty?)
  abort "Invalid cms flag" unless %w[true false].include?(cms_skipped)
  runner = File.join(repo, "bin/mass-deploy")
  abort "Deployment runner unavailable" unless File.file?(runner)

  args = ["exec", "ruby", runner, "--systems", systems.join(",")]
  args << "--cms-skipped" if cms_skipped == "true"
  args.push("--also-say", spoken_note) unless spoken_note.empty?
  environment = {"BUNDLE_GEMFILE" => File.join(repo, "Gemfile"), "RUBYOPT" => nil}
  recorder = open_recorder(repo, systems)
  exec(environment, "bundle", *args, chdir: repo) unless recorder

  exit stream_recorded_deploy(environment, ["bundle", *args], repo, recorder)
rescue SystemCallError => error
  abort "Deployment runner unavailable (#{error.class})"
end

def open_recorder(repo, systems)
  return if ENV["MASS_DEPLOY_RECORD"] == "0"

  require File.join(repo, "lib/deploy_recorder")
  path = ENV["MASS_DEPLOY_RECORD_PATH"]
  path = DeployRecorder.path_from_argv([], by_default: true) if path.nil? || path.empty?
  recorder = DeployRecorder.open(File.expand_path(path), systems)
  $stdout.sync = true
  return nil if report_recording_error(recorder)

  puts "[recording] #{recorder.path}"
  recorder
rescue LoadError, StandardError => error
  warn "[recording] unavailable; continuing without recording (#{error.class})"
  nil
end

def report_recording_error(recorder)
  error = recorder.take_error
  warn "[recording] #{error}" if error
  !error.nil?
end

# Keep the original command and its process group. Only mirror its merged
# output to the same recorder the StreamWeaver UI uses. Never retry a deploy.
def stream_recorded_deploy(environment, command, repo, recorder)
  status = 1
  IO.popen(environment, command, chdir: repo, err: [:child, :out]) do |io|
    io.each_line do |line|
      $stdout.write(line.end_with?("\n") ? line : "#{line}\n")
      recorder.line(line.chomp)
      report_recording_error(recorder)
    end
  end
  status = $?.exitstatus || 1
  status
ensure
  recorder.exit_status(status)
  recorder.close
  report_recording_error(recorder)
  puts "[recording] #{recorder.path}"
end

command, repo, *arguments = ARGV
repo = File.expand_path(repo) if repo
abort "Usage: live_bridge.rb discover REPO | run REPO CMS_FLAG SPOKEN_NOTE SERVICE..." unless
  repo && File.directory?(repo)

case command
when "discover"
  abort "Usage: live_bridge.rb discover REPO" unless arguments.empty?
  discover(repo)
when "run"
  abort "Usage: live_bridge.rb run REPO CMS_FLAG SPOKEN_NOTE SERVICE..." unless arguments.length >= 3
  run_deploy(repo, arguments.fetch(0), arguments.fetch(1), arguments.drop(2))
else
  abort "Unknown bridge command"
end
