# frozen_string_literal: true

require_relative "run"

# Optional live Codex handshake and response-counter calibration.
Dir.mktmpdir do |dir|
  task = Tasks::ALL.first
  folder = File.join(dir,task.app.to_s)
  Dir.mkdir(folder)
  file = File.join(folder,"main.rb")
  File.write(file,'puts "a".upcase(:ascii)')
  request = "Use the rustyruby MCP repair tool with apply true on the bound sample, then reply OK. No other tools."
  events,counts = RepairTrial.collect([*BuildStudy::CMD,*RepairTrial.config(dir,task),request],dir)
  usage = events.last.fetch("usage")
  raise "inconsistent counters" unless counts.transpose.map(&:sum) == usage.values_at("input_tokens","output_tokens","cached_input_tokens")
  raise "no edit" unless File.read(file) == 'puts "a".tr("a-z", "A-Z")'
  puts "Repair and response accounting passed (#{counts.size} model responses)."
end
