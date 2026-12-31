# frozen_string_literal: true

require_relative "run"
require_relative "../../lib/rustyruby/commands"
require_relative "../../lib/rustyruby/repair_loop"

# Offline follow-up. Does the repair loop alone recover each original file?
Dir.mktmpdir do |dir|
  RegressionSuite.prepare(dir)
  RepairTrial::SEEDS.each do |app,(relative,edits)|
    path = File.join(dir,app.to_s,relative)
    original = File.binread(path)
    changed = edits.reduce(original) { |text,(from,to)| text.gsub(from,to) }
    raise "missing seed" if original == changed
    File.binwrite(path,changed)
    entry = File.join(dir,app.to_s,"main.rb")
    result = RustyRuby::RepairLoop.new(entry).run(apply:true)
    raise result.inspect unless result[:ok] && File.binread(path) == original
    puts "#{app}: restored original source (#{result[:edits].size} edits)"
  end
end
