# frozen_string_literal: true
require_relative "../mcp_repair/run"
require "shellwords"

module MotionTrial
  module_function
  ROOT = File.expand_path("../..", __dir__)
  TASKS = {
    "gesture" => ["Add nod(t). Smoothly ease from 0 to 20 over ticks 100..300 then back to 0 over 300..500. Hold 0 outside.", "nod", [0,200,300,400], [100,150,250,350,450,500,750]],
    "speech" => ["Add mouth_tick(frame,lead,tempo). Subtract lead frames, scale elapsed by integer tempo percent (floor), clamp to 0..1000.", "mouth_tick", [[1,3,90],[13,3,120]], [[3,3,125],[6,4,75],[900,1,125],[6,1,125]]],
    "transition" => ["Add wipe(t,width). Ease from zero to width during ticks 200..600, holding endpoints, with integer interpolation.", "wipe", [[0,100],[400,100],[700,100]], [[200,71],[300,71],[500,33],[600,40]]],
    "control" => ["Add speed_click(current,steps) for the performer control. Each signed step changes speed by 5 percentage points. Clamp to 75..150.", "speed_click", [[100,-1],[150,1]], [[80,-9],[125,12],[75,0],[110,-4]]],
    "scene" => ["Repair the broken rise transition. It must start 42 pixels below, ease up to zero over 180 ticks and fade in with the same easing. Keep the SVG wrapper.", "rise", [0,130,220], [39,40,85,175,221]]
  }.freeze

  def expected(task,x)
    case task
    when "gesture" then "tween(0,20,ease(#{x},100,200))-tween(0,20,ease(#{x},300,200))"
    when "speech" then ((x[0]-x[1])*x[2]/100).clamp(0,1000).to_s
    when "transition" then "tween(0,#{x[1]},ease(#{x[0]},200,400))"
    when "control" then (x[0]+5*x[1]).clamp(75,150).to_s
    when "scene" then "rise(#{x},40,'art')"
    end
  end

  def probe(task,inputs,reference)
    lines = inputs.map do |x|
      args = task=="scene" ? "#{x},40,'art'" : Array(x).join(",")
      "puts " + (reference ? expected(task,x) : "#{TASKS[task][1]}(#{args})")
    end
    (["require_relative 'lib/motion'"]+lines).join("\n")+"\n"
  end

  def prepare(dir, task, arm)
    FileUtils.mkdir_p(dir+"/lib")
    %w[motion camera draw paper broadcast press].each do |name|
      FileUtils.cp(File.join(ENV.fetch("M"),"lib","#{name}.rb"),dir+"/lib")
    end
    path=dir+"/lib/motion.rb"
    answers=TASKS[task].last(2).map do |xs|
      File.write(dir+"/main.rb",probe(task,xs,true))
      out,status=Open3.capture2(RbConfig.ruby,"main.rb",chdir:dir)
      raise unless status.success?
      out
    end
    File.write(path,File.read(path).sub("tween(42, 0, p)","tween(0, 42, p)")) if task=="scene"
    File.write(dir+"/main.rb",probe(task,TASKS[task][2],false))
    root=arm=="baseline" ? ENV.fetch("BASE") : ROOT
    File.write(dir+"/rr", "#!/bin/sh\nexec env RUSTYRB_FORMAT=#{arm=="baseline" ? "human" : "compact"} #{Shellwords.escape(ENV.fetch("TRIAL_RUBY",RbConfig.ruby))} #{Shellwords.escape(root+'/bin/rustyrb')} \"$@\"\n")
    File.write(dir+"/check", "#!/bin/sh\nset -e\n./rr build --force main.rb --out app\n./app | diff -u expected -\n")
    File.write(dir+"/expected",answers.first)
    FileUtils.chmod(0755,[dir+"/rr",dir+"/check"])
    answers.last
  end

  def run(task,arm)
    dir=File.join(ENV.fetch("RUN"),task+"-"+arm)
    raise "use a fresh directory" if File.exist?(dir)
    expected=prepare(dir,task,arm)
    extra=arm=="discovery" ? " Use ./rr find TERM lib and ./rr show ID lib --sig for targeted discovery instead of a full map when useful." : ""
    prompt="Implement in lib/motion.rb only. #{TASKS.fetch(task).first} Use RustyRuby-compatible Ruby. Reuse local helpers. ./rr map --source lib lists methods.#{extra} Run ./check to build and test, fix failures. Stay in this directory. No network, installs or commits. Report briefly."
    start=Study.clock
    events,counts=RepairTrial.collect([*BuildStudy::CMD,prompt],dir)
    elapsed=Study.clock-start
    File.write(dir+".events",events.map(&:to_json).join("\n"))
    usage=RepairTrial.verify_usage(events,counts)
    calls=events.filter_map { |e| e["item"] if e["type"]=="item.completed" && e.dig("item","type")=="command_execution" }
    File.write(dir+"/main.rb",probe(task,TASKS[task][3],false))
    File.write(dir+"/expected",expected)
    _,ok=Open3.capture2e("./check",chdir:dir)
    row={task:task,arm:arm,seconds:elapsed.round(2),responses:counts.size,commands:calls.size,
         input:usage["input_tokens"],cached:usage["cached_input_tokens"],output:usage["output_tokens"],
         uncached:usage["input_tokens"]-usage["cached_input_tokens"]+usage["output_tokens"],
         tools:calls.flat_map { |c| c["command"].scan(%r{\./rr (map|find|show)\b}).flatten }.uniq,pass:ok.success?}
    File.write(dir+".json",JSON.generate(row))
    puts row.to_json
  end
end
ARGV.each { |arg| MotionTrial.run(*arg.split(":")) } if __FILE__==$PROGRAM_NAME
