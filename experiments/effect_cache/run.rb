# frozen_string_literal: true

require_relative "suite"

module CacheStudy
  module_function

  def setup(dir, task, mode)
    RegressionSuite.prepare(dir)
    app = File.join(dir,task.app.to_s)
    FileUtils.cp(File.join(__dir__,"../map_build/check.rb"),app)
    File.write(File.join(app,"public.json"),JSON.generate(Tasks.input(task.app,false)))
    File.write(File.join(dir,"check"), <<~SH, perm: 0755)
      #!/bin/sh
      set -e
      export PATH="$HOME/.cargo/bin:$PATH"
      export XDG_CACHE_HOME="$PWD/.cache" LC_ALL=en_US.UTF-8 CARGO_BUILD_JOBS=1 RUSTUP_AUTO_INSTALL=0
      export RR_CLI=#{Shellwords.escape(Tasks::CLI)}
      (cd #{task.app} && #{Shellwords.escape(BuildStudy::RUNNER)} check.rb public.json)
      exec #{Shellwords.escape(BuildStudy::RUNNER)} "$RR_CLI" test #{mode == "cached" ? "--cached" : ""} test
    SH
    start = Study.clock
    flags = mode == "cached" ? ["--cached"] : []
    out,err,ok = Open3.capture3({"XDG_CACHE_HOME"=>File.join(dir,".cache"),"CARGO_BUILD_JOBS"=>"1"},
      RbConfig.ruby, Tasks::CLI,"test",*flags,"test",chdir:dir)
    raise out + err unless ok.success? && out.include?("15 examples, 0 failures")
    (Study.clock - start).round(3)
  end

  def trial(dir, task, mode)
    warm = setup(dir,task,mode)
    start = Study.clock
    info = BuildStudy.context(task,"focus",File.join(dir,task.app.to_s))
    message = BuildStudy.prompt(task,info).sub("starting at main.rb","in #{task.app}/ starting at #{task.app}/main.rb").sub(
      "tests both Ruby and native", "tests both Ruby and native plus project regressions from the workspace root")
    message = yield(message, info) if block_given?
    events = []
    Open3.popen2(*BuildStudy::CMD,message, chdir:dir,pgroup:true,err:File::NULL) do |stdin,stdout,waiter|
      stdin.close
      begin
        Timeout.timeout(180) { stdout.each_line { |line| events << JSON.parse(line) } }
      rescue Timeout::Error
        Process.kill("KILL",-waiter.pid)
      end
    end
    elapsed = Study.clock - start
    File.write(dir+".events", events.map { |e| JSON.generate(e) }.join("\n"))
    items = events.filter_map { |e| e["item"] if e["type"] == "item.completed" && e.dig("item","type") == "command_execution" }
    checks = items.filter_map do |event|
      output = event["aggregated_output"].to_s
      next unless event["command"].include?("./check")
      if output.include?("15 examples, 0 failures") && event["exit_code"] == 0
        {pass: true, reused: output[/([0-9]+) reused/,1].to_i}
      else
        {pass: false}
      end
    end
    {app:task.app, mode:mode, prime_s:warm, seconds:elapsed.round(3), commands:items.size,
      checks:checks, **events.last.fetch("usage")}
  end

  def run(root)
    FileUtils.mkdir_p(root)
    Tasks::ALL.each_slice(2) do |pair|
      2.times do |round|
        pair.map.with_index do |task,i|
          Thread.new do
            mode = (i+round).even? ? "full" : "cached"
            dir = File.join(root,"#{task.app}-#{mode}")
            next if File.exist?(dir+".json")
            Dir.mkdir(dir)
            row = trial(dir,task,mode)
            File.write(dir+".json",JSON.generate(row))
            puts row.inspect
            STDOUT.flush
          end
        end.each(&:value)
      end
    end
  end
end

CacheStudy.run(File.expand_path(ARGV.fetch(0))) if $PROGRAM_NAME == __FILE__
