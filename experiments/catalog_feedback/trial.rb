# frozen_string_literal: true

# Use one compiler checkout per process, including its own toolchain and cache.
root, workspace, condition, app = ARGV
require File.join(root, "experiments/effect_cache/run")

module CatalogContext
  TOPICS = {scores: %w[Hash#[] Array#include?], match: %w[String#downcase String#[]],
            index: %w[Array#include?]}.freeze

  def context(task, arm, dir)
    context = super
    notes = TOPICS.fetch(task.app, []).map do |topic|
      row = RustyRuby::Catalog.lookup(topic)
      "#{topic} #{row[:signature]} #{row[:limits]}"
    end
    context + (notes.empty? ? "" : "Compiler catalog:\n#{notes.join("\n")}\n")
  end
end

if condition == "new"
  require File.join(root, "lib/rustyruby/catalog")
  BuildStudy.singleton_class.prepend(CatalogContext)
end
task = Tasks::ALL.find { |t| t.app.to_s == app }
row = CacheStudy.trial(workspace, task, "cached")
events = File.readlines(workspace+".events").map { |line| JSON.parse(line) }
commands = events.filter_map do |event|
  item = event["item"]
  item["aggregated_output"].to_s if event["type"] == "item.completed" && item["type"] == "command_execution"
end
row[:compile_failures] = commands.sum { |output| output.scan(/^compile failed: rustyrb:/).size }
row[:condition] = condition
File.write(workspace+".json", JSON.generate(row))
puts row.inspect
