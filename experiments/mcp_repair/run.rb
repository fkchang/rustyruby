# frozen_string_literal: true

require_relative "../effect_cache/run"

module RepairTrial
  module_function
  ARMS = %w[plain cli mcp].freeze
  SEEDS = {
    team: ["lib/team.rb", {"@members.length"=>"@members.size"}],
    scores: ["data.rb", {"parts.length"=>"parts.size"}],
    match: ["search.rb", {"tags.length"=>"tags.size", "letters.length"=>"letters.size"}]
  }.freeze

  def seed(app, task)
    relative, edits = SEEDS.fetch(task.app)
    path = File.join(app, relative)
    text = File.read(path)
    edits.each do |original,replacement|
      raise "missing seed" unless text.include?(original)
      text = text.gsub(original,replacement)
    end
    File.write(path,text)
  end

  def write_launcher(dir)
    File.write(File.join(dir,"rustyrb"), <<~SH, perm: 0755)
      #!/bin/sh
      exec #{Shellwords.escape(BuildStudy::RUNNER)} #{Shellwords.escape(Tasks::CLI)} "$@"
    SH
  end

  def verify_usage(events, counts)
    usage = events.last.fetch("usage")
    actual = counts.transpose.map(&:sum)
    expected = usage.values_at("input_tokens","output_tokens","cached_input_tokens")
    raise "counts differ: #{actual} / #{expected}" unless actual == expected
    usage
  end

  def metrics(events, task, arm, seeded, elapsed, counts, usage)
    items = events.filter_map { |event| event["item"] if event["type"] == "item.completed" }
    commands = items.select { |item| item["type"] == "command_execution" }
    tools = items.select { |item| item["type"] == "mcp_tool_call" }
    outputs = commands.map { |item| item["aggregated_output"].to_s } + tools.map { |item| item["result"].to_s }
    checks = commands.select { |item| item["command"].include?("./check") }
    passed = checks.last && checks.last["exit_code"] == 0 && checks.last["aggregated_output"].include?("15 examples, 0 failures")
    {app:task.app,arm:arm,seeded:seeded,seconds:elapsed.round(3),model_calls:counts.size,
      commands:commands.size,mcp:tools.size,help:commands.count { |i| i["command"].include?("--help") },
      cli_repair:commands.count { |i| i["command"].include?("./rustyrb repair") && i["command"].include?("--apply") },
      applied:outputs.any? { |out| out.include?("file(s) written") },public:!!passed,
      failures:outputs.sum { |out| out.scan(/^compile failed: rustyrb:/).size }, **usage}
  end

  def self.requests
    Tasks::ALL.map { |task| [task,false] } + SEEDS.keys.map { |app| [Tasks::ALL.find { |task| task.app == app },true] }
  end

  def prepare(dir,task,seeded,arm)
    CacheStudy.setup(dir,task,"cached")
    app = File.join(dir, task.app.to_s)
    info = BuildStudy.context(task,"focus",app)
    seed(app, task) if seeded
    if arm == "integrated"
      path = File.join(dir,"check")
      command = [BuildStudy::RUNNER, Tasks::CLI, "repair", "--apply", "#{task.app}/main.rb"].shelljoin
      File.write(path, File.read(path).sub("set -e\n") { "set -e\n#{command}\n" })
    end
    write_launcher(dir) if arm == "cli"
    info
  end

  def config(dir,task)
    options = {command:BuildStudy::RUNNER,args:[Tasks::CLI,"mcp","--allow-write","#{task.app}/main.rb"],
      cwd:dir,default_tools_approval_mode:"approve",required:true}
    options.flat_map { |k,v| ["-c","mcp_servers.rustyruby.#{k}=#{JSON.generate(v)}"] }
  end

  def prompt(task,info,seeded,arm)
    entry = "#{task.app}/main.rb"
    tool = case arm
    when "cli" then "After editing, use ./rustyrb repair in apply mode on #{entry} before ./check. Self-documenting --help is available."
    when "mcp" then "After editing, use the rustyruby MCP repair tool in apply mode on its bound entry before ./check."
    end
    <<~TEXT
      Implement the requested change in #{entry}. Relevant method: #{task.focus}.
      #{task.request}
      #{seeded ? "The starting code also needs Ruby compatibility fixes. Preserve its other behavior." : ""}
      #{tool}
      Edit only this application. Run ./check from the workspace root and fix failures. It compiles RustyRuby, checks Ruby and native output and runs the project regression suite. Hidden inputs vary. Preserve the harness. No hardcoding, network or delegation. Work only inside this folder. Finish with one sentence.
      #{info}
    TEXT
  end

  # The CLI emits two views of each event. Keep only the numeric fields
  # from the redacted copy. Exclude transport warm-up (2 input, 0 output).
  def completions(stream)
    stream.each_line.filter_map do |line|
      next unless line.include?("response.completed") && line.include?("codex.sse_event")
      next if line.include?("user.account_id=")
      counts = %w[input output cached].map { |k| Integer(line[/\b#{k}_token_count=(\d+)/,1]) }
      counts unless counts == [2,0,0]
    end
  end

  def collect(cmd,dir)
    events = []
    counts = nil
    Open3.popen3({"RUST_LOG"=>"codex_otel=trace"},*cmd,chdir:dir,pgroup:true) do |input,out,err,waiter|
      input.close
      reader = Thread.new { completions(err) }
      begin
        Timeout.timeout(180) { out.each_line { |line| events << JSON.parse(line) } }
      rescue Timeout::Error
        Process.kill("KILL",-waiter.pid)
      end
      counts = reader.value
    end
    [events, counts]
  end

  def session(root,task,seeded,arm)
    label = "#{seeded ? 'seed-' : ''}#{task.app}-#{arm}"
    dir = File.join(root,label)
    return if File.exist?(dir+".json")
    Dir.mkdir(dir)
    info = prepare(dir,task,seeded,arm)
    flags = arm == "mcp" ? config(dir,task) : []
    cmd = [*BuildStudy::CMD,*flags,prompt(task,info,seeded,arm)]
    start = Study.clock
    events, counts = collect(cmd,dir)
    elapsed = Study.clock - start
    File.write(dir+".events",events.map { |event| JSON.generate(event) }.join("\n"))
    usage = verify_usage(events, counts)
    row = metrics(events, task, arm, seeded, elapsed, counts, usage)
    save(dir, row)
  end

  def save(dir, row)
    File.write(dir+".json",JSON.generate(row))
    puts row.inspect
    STDOUT.flush
  end

  def follow_up(root)
    requests.each_slice(2) do |pair|
      pair.map do |task,seeded|
        Thread.new { session(root,task,seeded,"integrated") }
      end.each(&:value)
    end
  end

  def run(root)
    # Latin square order, with unrelated tasks in concurrent lanes.
    requests.each_slice(2).with_index do |pair,k|
      3.times do |j|
        pair.map.with_index do |(task,seeded),i|
          arm = ARMS[(2*k+i+j)%3]
          Thread.new { session(root,task,seeded,arm) }
        end.each(&:value)
      end
    end
  end
end

if $PROGRAM_NAME == __FILE__
  root = File.realpath(ARGV.fetch(0))
  ARGV[1] == "--follow-up" ? RepairTrial.follow_up(root) : RepairTrial.run(root)
end
