require "json"

class MassDeployReplay
  attr_reader :systems, :entries

  def initialize(systems, entries)
    @systems = systems
    @entries = entries
  end
end

def mass_deploy_event_due?(entry, elapsed_ms)
  entry.fetch("at_ms").to_i <= elapsed_ms
end

def read_mass_deploy_replay(path)
  entries = File.read(path).lines.map { |line| JSON.parse(line) }
  abort "Recording is empty" if entries.empty?

  header = entries.fetch(0)
  abort "Invalid recording header" unless header.is_a?(Hash) &&
    header.key?("type") && header.fetch("type") == "header" &&
    header.key?("version") && header.fetch("version") == 1 &&
    header.key?("systems") && header.fetch("systems").is_a?(Array)

  raw_systems = header.fetch("systems")
  systems = [""]
  systems = systems.reject { |name| name.empty? }
  index = 0
  while index < raw_systems.length
    raw_name = raw_systems.fetch(index)
    abort "Invalid recording service" unless raw_name.is_a?(String)
    name = raw_name.to_s
    abort "Invalid recording service" if name.empty? || systems.include?(name) ||
      name.split("\n", -1).length > 1 || name.split("\r", -1).length > 1
    systems << name
    index = index + 1
  end
  abort "Recording has no services" if systems.empty?

  previous = 0
  exited = false
  index = 1
  while index < entries.length
    event = entries.fetch(index)
    abort "Invalid recording event" unless event.is_a?(Hash) &&
      event.key?("type") && event.fetch("type").is_a?(String) &&
      event.key?("at_ms") && event.fetch("at_ms").is_a?(Integer)
    abort "Event after recorded exit" if exited
    at_ms = event.fetch("at_ms").to_i
    abort "Invalid event timestamp" if at_ms < previous || at_ms < 0
    previous = at_ms
    kind = event.fetch("type").to_s
    if kind == "line"
      abort "Invalid output line" unless event.key?("text") && event.fetch("text").is_a?(String)
    elsif kind == "exit"
      abort "Invalid exit status" unless event.key?("status") &&
        event.fetch("status").is_a?(Integer) &&
        event.fetch("status").to_i >= 0 && event.fetch("status").to_i <= 255
      exited = true
    else
      abort "Unknown recording event"
    end
    index = index + 1
  end
  abort "Recording ended without an exit event" unless exited
  MassDeployReplay.new(systems, entries)
end
