require_relative "tasks"
require_relative "../map_matched/run"
require "shellwords"

module BuildStudy
  module_function
  ARMS = %w[plain full compact focus].freeze
  CMD = Study::CMD.map { |s| s == "read-only" ? "workspace-write" : s }.freeze
  RUBY = File.expand_path("~/.rvm/wrappers/ruby-#{RUBY_VERSION}/ruby")
  RUNNER = File.executable?(RUBY) ? RUBY : RbConfig.ruby

  def prepare(task,dir)
    Tasks.files(task.app).each do |name, src|
      file = File.join(dir,name)
      FileUtils.mkdir_p(File.dirname(file))
      File.write(file,src)
    end
    File.write(File.join(dir,"public.json"),JSON.generate(Tasks.input(task.app,false)))
    FileUtils.cp(File.join(__dir__,"check.rb"),dir)
    File.write(File.join(dir,"check"), <<~SH, perm: 0755)
      #!/bin/sh
      export LC_ALL=en_US.UTF-8 CARGO_BUILD_JOBS=1 RUSTUP_AUTO_INSTALL=0
      export PATH="$HOME/.cargo/bin:$PATH"
      export RR_CLI=#{Shellwords.escape(Tasks::CLI)}
      exec #{Shellwords.escape(RUNNER)} check.rb public.json
    SH
  end

  def context(task,arm,dir)
    return "" if arm == "plain"
    flags = arm == "full" ? [] : ["--compact"]
    flags += ["--focus",task.focus] if arm == "focus"
    out,err,ok = Open3.capture3(RbConfig.ruby,Tasks::CLI,"map",*flags,"main.rb", chdir: dir)
    raise err unless ok.success?
    "rustyrb map #{flags.join(' ')} main.rb\n#{out}"
  end

  def prompt(task,info)
    <<~TEXT
      Implement this change in the local Ruby application starting at main.rb. Relevant method: #{task.focus}.
      #{task.request}
      You must edit the application, run ./check (compiles via RustyRuby, tests both Ruby and native), and fix failures. The supported Ruby subset is limited. Use simple operations similar to existing source. Hidden tests vary inputs. Do not change the test harness, hardcode answers, or read outside this directory. Only use local shell and edits, no network or delegation. Stay focused. Finish with a one-sentence status.
      #{info}
    TEXT
  end

  def trial(task,arm,dir)
    prepare(task,dir)
    start = Study.clock
    info = context(task,arm,dir)
    message = prompt(task,info)
    prep = Study.clock - start
    events = []
    Open3.popen2(*CMD,message, chdir: dir,pgroup: true,err: File::NULL) do |stdin,stdout,waiter|
      stdin.close
      begin
        Timeout.timeout(180) { stdout.each_line { |line| events << JSON.parse(line) } }
      rescue Timeout::Error
        Process.kill("KILL",-waiter.pid)
      end
    end
    elapsed = Study.clock - start
    File.write(File.join(dir,"events.log"), events.map { |e| JSON.generate(e) }.join("\n"))
    items = events.select { |e| e["type"] == "item.completed" }.map { |e| e.fetch("item") }
    cmds = items.select { |i| i["type"] == "command_execution" }
    checks = cmds.filter_map do |cmd|
      next unless cmd["command"].include?("./check")
      cmd["aggregated_output"].to_s[/PASS Ruby and compiled|test failed|compile failed|timeout/] || "other"
    end
    {app: task.app,arm: arm,seconds: elapsed.round(3),prep: prep.round(3),context_bytes: info.bytesize,
      commands: cmds.size,checks: checks, **(events.last["usage"] || {})}
  end

  def run(root)
    FileUtils.mkdir_p(root)
    # Two simultaneous sessions at most, on distinct tasks. One build job per session.
    order = [[0,1,3,2],[1,2,0,3],[2,3,1,0],[3,0,2,1],[0,2,1,3],[3,1,2,0]]
    Tasks::ALL.each_slice(2).with_index do |tasks,i|
      4.times do |j|
        tasks.map.with_index do |task,k|
          Thread.new do
            arm = ARMS.fetch(order[2*i+k][j])
            dir = File.join(root,"#{task.app}-#{arm}")
            next if File.exist?(dir+".json")
            Dir.mkdir(dir)
            result = trial(task,arm,dir)
            File.write(dir+".json",JSON.generate(result))
            puts result.inspect
            STDOUT.flush
          end
        end.each(&:value)
      end
    end
  end
end

BuildStudy.run(File.expand_path(ARGV.fetch(0))) if $PROGRAM_NAME == __FILE__
