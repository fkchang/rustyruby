# frozen_string_literal: true

require_relative "../effect_cache/run"
require_relative "../../lib/rustyruby/agent_context"

module RepeatedStudy
  module_function

  WORKFLOW = "Run ./check from the workspace root and fix failures. It compiles and tests Ruby, native output and regressions. Hidden inputs vary. Never edit the harness or hardcode answers. Only use local shell and edits within this directory, no network or delegation. Finish with one sentence."
  ROUNDS = 3

  def record(target, task, mode, round)
    row = JSON.parse(File.read(target+".json"))
    failures = File.readlines(target+".events").sum do |line|
      event = JSON.parse(line)
      next 0 unless event["type"] == "item.completed" && event.dig("item","type") == "command_execution"
      event["item"]["aggregated_output"].to_s.scan(/^compile failed: rustyrb:/).size
    end
    row.merge!("round"=>round,"condition"=>mode,"compile_failures"=>failures)
    File.write(target+".json", JSON.generate(row))
    File.write(target+".done","ok\n")
    puts [round,task.app,mode,row["seconds"],failures,row["input_tokens"]-row["cached_input_tokens"]+row["output_tokens"]].join(" ")
    STDOUT.flush
  end

  def proposed(dir, task)
    row = CacheStudy.trial(dir,task,"cached") do |_previous, info|
      RustyRuby::AgentContext.render(task.request, entry: "#{task.app}/main.rb",
        focus: task.focus, map: info.lines.drop(1).join, workflow: WORKFLOW)
    end
    File.write(dir+".json", JSON.generate(row))
  end

  def baseline(dir,task)
    script = File.expand_path("../catalog_feedback/trial.rb",__dir__)
    ok = system(RbConfig.ruby, script, Cases::ROOT, dir, "new", task.app.to_s, out: File::NULL)
    raise "baseline failed in #{dir}" unless ok
  end

  def session(root, task, round, mode)
    target = File.join(root,"#{round}-#{task.app}-#{mode}")
    return if File.file?(target+".done")
    # Reuse the path only. Each invocation starts with a new directory and
    # moves it away on completion, including its private native test cache.
    dir = mode == "stable" ? File.join(root,"current") : target
    Dir.mkdir(dir)
    mode == "stable" ? proposed(dir,task) : baseline(dir,task)
    if dir != target
      ["", ".json", ".events"].each { |suffix| File.rename(dir+suffix,target+suffix) }
    end
    record(target, task, mode, round)
  end

  def run(root)
    ROUNDS.times do |n|
      Tasks::ALL.rotate(n*2).each_slice(2) do |pair|
        2.times do |order|
          # Exactly one treatment and one control, working on distinct tasks.
          pids = pair.map.with_index do |task,i|
            mode = (n+order+i).even? ? "baseline" : "stable"
            Process.spawn(RbConfig.ruby, __FILE__, "--one", root, task.app.to_s, (n+1).to_s, mode)
          end
          raise "incomplete pair" unless pids.map { |pid| Process.wait2(pid).last.success? }.all?
        end
      end
    end
  end
end

if $PROGRAM_NAME == __FILE__
  if ARGV.first == "--one"
    _,root,app,round,mode = ARGV
    RepeatedStudy.session(root, Tasks::ALL.find { |task| task.app.to_s == app }, Integer(round),mode)
  else
    RepeatedStudy.run(File.realpath(ARGV.fetch(0)))
  end
end
