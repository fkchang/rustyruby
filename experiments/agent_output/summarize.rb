# frozen_string_literal: true
require "json"

files = ARGV.fetch(0)
rows = Dir[File.join(files,"*.json")].sort.map do |path|
  row = JSON.parse(File.read(path))
  events = File.readlines(path.delete_suffix(".json")+".events").map { |line| JSON.parse(line) }
  commands = events.filter_map { |e| e["item"] if e["type"]=="item.completed" && e.dig("item","type")=="command_execution" }
  # Count actual invocations. Reading the check script does not run it.
  checks = commands.select { |c| c["command"].match?(%r{(?:[;&'"\n]| -l?c )\s*\./check\b}) }
  raise "review missing check #{path}" if checks.empty?
  row["failed_checks"] = checks.count { |c| c["exit_code"] != 0 }
  row["checks"] = checks.size
  if row["task"]=="gesture"
    actual = IO.popen([File.join(path.delete_suffix(".json"),"app")], &:read).lines.map { |line| Integer(line) }
    row["nod_output"] = actual
  end
  row
end
raise "expected 15 trials" unless rows.size==15
File.write(File.join(__dir__,"results.jsonl"),rows.map(&:to_json).join("\n")+"\n")
rows.group_by { |r| r["arm"] }.each do |name, group|
  totals = %w[seconds responses commands input cached output uncached failed_checks checks].to_h do |key|
    [key, group.sum { |row| row.fetch(key) }.round(2)]
  end
  p [name,totals,group.count { |r| r["pass"] }]
end
