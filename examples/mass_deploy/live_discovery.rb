require "json"

class LiveDiscovery
  attr_reader :systems, :title, :elsewhere_note, :unrecognized_note,
    :spoken_note, :cms_skipped, :error

  def initialize(systems, title, elsewhere_note, unrecognized_note, spoken_note, cms_skipped, error)
    @systems = systems
    @title = title
    @elsewhere_note = elsewhere_note
    @unrecognized_note = unrecognized_note
    @spoken_note = spoken_note
    @cms_skipped = cms_skipped
    @error = error
  end
end

def failed_live_discovery(message)
  names = [""]
  names = names.reject { |name| name.empty? }
  LiveDiscovery.new(names, "", "", "", "", false, message)
end

def valid_live_note?(data, name)
  return false unless data.key?(name)
  value = data.fetch(name)
  value.nil? || value.is_a?(String)
end

def live_note(data, name)
  value = data.fetch(name)
  value.nil? ? "" : value.to_s
end

def parse_live_discovery(lines)
  return failed_live_discovery("Candidate discovery returned no single envelope") unless lines.length == 1
  data = JSON.parse(lines.fetch(0))
  return failed_live_discovery("Invalid candidate envelope") unless data.is_a?(Hash) &&
    data.key?("type") && data.fetch("type") == "discovery" &&
    data.key?("version") && data.fetch("version") == 1 &&
    data.key?("title") && data.fetch("title").is_a?(String) &&
    data.key?("systems") && data.fetch("systems").is_a?(Array) &&
    data.key?("cms_skipped") &&
    (data.fetch("cms_skipped") == true || data.fetch("cms_skipped") == false)

  title = data.fetch("title").to_s
  return failed_live_discovery("Invalid candidate title") unless title.end_with?(" deploy") &&
    title.split("/", -1).length >= 3
  return failed_live_discovery("Invalid candidate notes") unless
    valid_live_note?(data, "elsewhere_note") && valid_live_note?(data, "unrecognized_note") &&
    valid_live_note?(data, "spoken_note")

  raw_names = data.fetch("systems")
  names = [""]
  names = names.reject { |name| name.empty? }
  index = 0
  while index < raw_names.length
    raw_name = raw_names.fetch(index)
    return failed_live_discovery("Invalid candidate service") unless raw_name.is_a?(String)
    name = raw_name.to_s
    return failed_live_discovery("Invalid candidate service") if name.empty? ||
      names.include?(name) || name.split("\n", -1).length > 1 || name.split("\r", -1).length > 1
    names << name
    index = index + 1
  end

  LiveDiscovery.new(names, title, live_note(data, "elsewhere_note"),
    live_note(data, "unrecognized_note"), live_note(data, "spoken_note"),
    data.fetch("cms_skipped") == true, "")
end
