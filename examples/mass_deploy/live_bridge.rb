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
  exec({"BUNDLE_GEMFILE" => File.join(repo, "Gemfile"), "RUBYOPT" => nil},
    "bundle", *args, chdir: repo)
rescue SystemCallError => error
  abort "Deployment runner unavailable (#{error.class})"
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
