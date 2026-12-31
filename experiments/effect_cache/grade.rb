# frozen_string_literal: true

require_relative "run"
require_relative "../map_build/grade"

module Replay
  module_function

  def copy_application(source, d, task)
    target = File.join(d,task.app.to_s)
    paths = Dir.glob("**/*.rb", base: source) - ["check.rb"]
    raise "removed fixture" unless (RegressionSuite.files(task.app).keys - paths).empty?
    paths.each do |file|
      dest = File.join(target,file)
      FileUtils.mkdir_p(File.dirname(dest))
      FileUtils.cp(File.join(source,file),dest)
    end
  end

  def regressions(dir, cached)
    start = Study.clock
    flags = cached ? ["--cached"] : []
    out, err, status = Open3.capture3({"XDG_CACHE_HOME"=>File.join(dir,".cache"),"CARGO_BUILD_JOBS"=>"1"},
      RbConfig.ruby,Tasks::CLI,"test",*flags,"test",chdir: dir)
    elapsed = Study.clock - start
    warn "#{out}#{err}" unless status.success?
    {seconds:elapsed.round(3),pass:status.success? && out.include?("15 examples, 0 failures"),
     reused:out[/([0-9]+) reused/,1].to_i}
  end

  def grade(task, dir, first)
    row = JSON.parse(File.read(dir+".json"),symbolize_names: true)
    source = File.join(dir, task.app.to_s)
    public_and_hidden = Dir.mktmpdir { |d| GradeBuild.test_copy(task,source,d) }
    # Rebuild an untouched suite before applying the agent's changes. Both
    # modes then execute against the same final source with independent builds.
    timings = Dir.mktmpdir do |d|
      RegressionSuite.prepare(d)
      raise "failed to prime" unless regressions(d,true)[:pass]
      copy_application(source, d, task)
      order = first ? [:cached,:full] : [:full,:cached]
      order.to_h { |arm| [arm,regressions(d,arm == :cached)] }
    end
    row.merge(public_and_hidden).merge(replay:timings)
  end
end

if $PROGRAM_NAME == __FILE__
  root = File.expand_path(ARGV.fetch(0))
  Tasks::ALL.each_with_index do |task,i|
    %w[full cached].each_with_index do |mode,j|
      dir = File.join(root,"#{task.app}-#{mode}")
      puts JSON.generate(Replay.grade(task,dir,(i+j).even?))
    end
    STDOUT.flush
  end
end
