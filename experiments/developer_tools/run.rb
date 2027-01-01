# frozen_string_literal: true

require_relative "../mcp_repair/run"

module MatchedTools
  ROUNDS = 2
  module_function

  def names
    RepairTrial.requests.map { |task,seeded| (seeded ? "seed-" : "") + task.app.to_s }
  end

  def start(root, name, arm, round, script = "session.rb")
    folder = File.join(root,"#{round}-#{name}-#{arm}")
    return if File.exist?(folder+".json")
    Dir.mkdir(folder)
    compiler = arm == "base" ? @baseline : Cases::ROOT
    Process.spawn(RbConfig.ruby,File.join(__dir__,script),compiler,folder,name,arm,round.to_s)
  end

  def run(baseline,root,tasks: names,script: "session.rb")
    @baseline = File.realpath(baseline)
    raise "wrong baseline" unless IO.popen(["git","-C",@baseline,"rev-parse","HEAD"], &:read).strip == "355b3890c26bf107a1baddb391d765b952ea89e6"
    ROUNDS.times do |round|
      tasks.rotate(round*2).each_slice(2) do |batch|
        2.times do |order|
          jobs = batch.map.with_index do |name,i|
            arm = (round+order+i).even? ? "base" : "tools"
            start(root,name,arm,round+1,script)
          end
          raise "incomplete pair" unless jobs.compact.map { |pid| Process.wait2(pid).last.success? }.all?
        end
      end
    end
  end
end

MatchedTools.run(ARGV.fetch(0), File.realpath(ARGV.fetch(1))) if $PROGRAM_NAME == __FILE__
