require "parallel"
require_relative "deployments"

def deploy_selected(systems, runner, recording)
  first = "admin"
  if systems.include?(first)
    return false unless deploy(first, runner, recording)
  end

  remaining = systems.reject { |name| name == first }
  results = Parallel.map(remaining, in_threads: 4) do |name|
    deploy(name, runner, recording)
  end
  results.all?
end

recording = ARGV.fetch(0, "experiments/mass_deploy/admin-replay.jsonl")
runner = ARGV.fetch(1, "experiments/mass_deploy/replay_runner")
systems = selected_systems(runner, recording)
puts "Selected services:"
systems.each { |name| puts name }
puts "Start replay? [y/N]"
if STDIN.gets.to_s.chomp == "y"
  exit 1 unless deploy_selected(systems, runner, recording)
end
