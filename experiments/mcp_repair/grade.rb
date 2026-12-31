# frozen_string_literal: true

require_relative "run"

root = File.realpath(ARGV.fetch(0))
grader = File.expand_path("../catalog_feedback/grade.rb",__dir__)
sessions = RepairTrial.requests.product(RepairTrial::ARMS+["integrated"])
sessions.each_slice(2) do |batch|
  jobs = batch.map do |(task,seeded),arm|
    dir = File.join(root,"#{seeded ? 'seed-' : ''}#{task.app}-#{arm}")
    IO.popen([RbConfig.ruby,grader,"--session",Cases::ROOT,dir,task.app.to_s])
  end
  jobs.each do |job|
    output = job.read
    job.close
    raise "independent checks failed to run" unless $?.success?
    puts JSON.generate(JSON.parse(output))
    STDOUT.flush
  end
end
