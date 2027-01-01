# frozen_string_literal: true

root, dir, name, arm, round = ARGV
require File.join(root, "experiments/mcp_repair/run")

module ToolSession
  module_function

  def prepare(dir, task, seeded, arm)
    info = RepairTrial.prepare(dir, task, seeded, "plain")
    RepairTrial.write_launcher(dir)
    skills = File.join(dir, ".agents/skills")
    FileUtils.mkdir_p(skills)
    FileUtils.cp_r(File.join(Cases::ROOT, ".agents/skills/rustyruby"), skills)
    reactive_check(dir, task) if arm == "tools"
    info
  end

  def reactive_check(dir, task)
    script = File.join(dir, "check")
    checker = File.read(File.join(dir, task.app.to_s, "check.rb"))
    raise "fixture drift" unless checker.include?('"build", "main.rb"')
    checker.sub!('"build", "main.rb"', '"verify", "--repair", "main.rb"')
    checker.sub!('  abort "compile failed:', '  puts error.lines.grep(/file[(]s[)] written/) if ok' + "\n" + '  abort "compile failed:')
    File.write(File.join(dir, "verify_check.rb"), checker)
    File.write(script, File.read(script).sub(" check.rb public.json", " ../verify_check.rb public.json"))
  end

  def measure(dir, message)
    start = Study.clock
    events, counts = RepairTrial.collect([*BuildStudy::CMD,message], dir)
    elapsed = Study.clock-start
    File.write(dir+".events",events.map { |e| JSON.generate(e) }.join("\n"))
    usage = RepairTrial.verify_usage(events,counts)
    [events, counts, elapsed, usage]
  end

  def run(dir, name, arm, round)
    task,seeded = RepairTrial.requests.find { |t,s| (s ? "seed-" : "") + t.app.to_s == name }
    info = prepare(dir,task,seeded,arm)
    message = RepairTrial.prompt(task, info, seeded, "plain")
    events,counts,elapsed,usage = measure(dir,message)
    row = RepairTrial.metrics(events, task, arm, seeded, elapsed, counts, usage)
    row[:round] = Integer(round)
    RepairTrial.save(dir,row)
  end
end

ToolSession.run(dir,name,arm,round)
