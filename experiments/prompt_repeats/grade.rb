# frozen_string_literal: true

require_relative "run"

# Run only on local workspaces whose agent edits have been reviewed.
def grade_pair(root, task, round)
  jobs = %w[baseline stable].map do |mode|
    dir = File.join(root,"#{round}-#{task.app}-#{mode}")
    raise "incomplete #{dir}" unless File.file?(dir+".done")
    IO.popen([RbConfig.ruby,File.expand_path("../catalog_feedback/grade.rb",__dir__),
      "--session",Cases::ROOT,dir,task.app.to_s])
  end
  jobs.each do |job|
    output = job.read
    job.close
    raise "grader failed on #{task.app}" unless $?.success?
    puts JSON.generate(JSON.parse(output))
    STDOUT.flush
  end
end

root = File.realpath(ARGV.fetch(0))
1.upto(RepeatedStudy::ROUNDS) do |round|
  Tasks::ALL.each { |task| grade_pair(root,task,round) }
end
