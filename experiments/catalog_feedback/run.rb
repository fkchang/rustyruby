# frozen_string_literal: true

require "fileutils"
require "rbconfig"
require_relative "../effect_cache/suite"

baseline, work = ARGV.map { |p| File.realpath(p) }
abort "Use a clean baseline checkout of fad7e03" unless IO.popen(["git","-C",baseline,"rev-parse","HEAD"], &:read).strip == "fad7e0393eaf59ebdd8efc6bc1e70c06fcc35b6d"
Tasks::ALL.each_slice(2) do |pair|
  2.times do |round|
    jobs = pair.map.with_index do |task,i|
      condition = (i+round).even? ? "old" : "new"
      dir = File.join(work,"#{task.app}-#{condition}")
      next if File.file?(dir+".json")
      Dir.mkdir(dir)
      root = condition == "old" ? baseline : Cases::ROOT
      Process.spawn(RbConfig.ruby,File.join(__dir__,"trial.rb"),root,dir,condition,task.app.to_s)
    end
    statuses = jobs.compact.map { |pid| Process.wait2(pid).last.success? }
    abort "Incomplete session" unless statuses.all?
  end
end
