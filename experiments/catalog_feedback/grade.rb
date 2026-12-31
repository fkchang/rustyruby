# frozen_string_literal: true

# Use the originating compiler to replay public and withheld cases, then run
# the entire native suite with fresh tests and no result cache.
require "json"
require "rbconfig"

if ARGV.first == "--session"
  _, root, dir, app = ARGV
  require File.join(root,"experiments/effect_cache/grade")
  task = Tasks::ALL.find { |entry| entry.app.to_s == app }
  src = File.join(dir, app)
  checked = Dir.mktmpdir { |d| GradeBuild.test_copy(task,src,d) }
  suite = Dir.mktmpdir do |d|
    RegressionSuite.prepare(d)
    paths = Dir.glob("**/*.rb",base:src) - ["check.rb"]
    raise "removed source" unless (RegressionSuite.files(task.app).keys - paths).empty?
    paths.each do |file|
      path = File.join(d,app,file)
      FileUtils.mkdir_p(File.dirname(path))
      FileUtils.cp(File.join(src,file),path)
    end
    Replay.regressions(d,false)
  end
  row = JSON.parse(File.read(dir+".json"))
  puts JSON.generate(row.merge(checked).merge(suite:suite))
else
  require_relative "../effect_cache/suite"
  baseline, work = ARGV.map { |p| File.realpath(p) }
  Tasks::ALL.each do |task|
    jobs = {"old"=>baseline, "new"=>Cases::ROOT}.map do |condition,root|
      dir = File.join(work,"#{task.app}-#{condition}")
      IO.popen([RbConfig.ruby,__FILE__,"--session",root,dir,task.app.to_s])
    end
    jobs.each do |job|
      result = job.read
      job.close
      raise "replay failed" unless $?.success?
      puts JSON.generate(JSON.parse(result))
    end
    STDOUT.flush
  end
end
