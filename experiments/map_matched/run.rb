require_relative "cases"
require "json"
require "open3"
require "tmpdir"
require "fileutils"
require "timeout"

module Study
  module_function

  def capture(command, message, dir, timeout)
    events = []
    Open3.popen2(*command, message, chdir: dir, pgroup: true, err: File::NULL) do |stdin, stdout, waiter|
      stdin.close
      begin
        Timeout.timeout(timeout) { stdout.each_line { |line| events << JSON.parse(line) } }
      rescue Timeout::Error
        Process.kill("KILL", -waiter.pid)
      end
    end
    events
  end

  def fixture(app)
    Dir.mktmpdir("rr-pair") do |dir|
      Cases.sources(app).each do |name, body|
        file = File.join(dir, name)
        FileUtils.mkdir_p(File.dirname(file))
        File.write(file, body)
      end
      yield dir
    end
  end

  def map(dir)
    out, err, status = Open3.capture3(RbConfig.ruby, File.join(Cases::ROOT,"bin/rustyrb"), "map", "main.rb", chdir: dir)
    raise err unless status.success?
    out
  end

  def prompt(task, context)
    format = if task.id.start_with?("N")
      'Return only a JSON array of method names. Use Owner#name for instance methods and bare names for top-level helpers. Omit builtins and top-level statements. Include only methods reachable from main.rb.'
    else
      'Return only a JSON array of replacements, each [relative_path, exact_old_text, new_text] as three strings. Each replaces ALL occurrences in that file. Change only the required literal(s) in place, preserving formatting and numeric types. Include surrounding text to disambiguate as needed.'
    end
    <<~PROMPT
      Inspect the local Ruby program starting at main.rb. Only use read-only shell commands within this folder to read source. No edits, running the program, external tools, delegation, or network. Work efficiently.
      #{task.request}
      #{format}
      #{context}
    PROMPT
  end

  CMD = %w[codex exec --ignore-user-config --ephemeral --no-subagents --skip-git-repo-check
    --disable apps --disable plugins --disable memories --json -s read-only -m gpt-6.2-sol
    -c model_reasoning_effort="low" -c approval_policy="never"].freeze

  def clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)

  def trial(task, arm, dir)
    start = clock
    context = arm == "map" ? "Compiler method map for this entry:\n#{map(dir)}" : ""
    message = prompt(task, context)
    launched = clock
    events = capture(CMD, message, dir, 90)
    seconds = clock - start
    usage = events.last&.fetch("usage", nil)
    raise events.last(2).inspect unless usage
    items = events.select { |e| e["type"] == "item.completed" }.map { |e| e.fetch("item") }
    answer = items.reverse.find { |i| i["type"] == "agent_message" }&.fetch("text")
    {id: task.id, arm: arm, seconds: seconds.round(3), prep: (launched - start).round(3),
     reads: items.count { |i| i["type"] == "command_execution" }, **usage, answer: answer}
  end

  def run(path)
    previous = File.exist?(path) ? File.readlines(path).map { |l| JSON.parse(l).values_at("id","arm") } : []
    Cases::TASKS.each_with_index do |task, i|
      arms = %w[plain map]
      arms.reverse! if i.odd?
      arms.each do |arm|
        next if previous.include?([task.id,arm])
        row = fixture(task.app) { |dir| trial(task, arm, dir) }
        File.open(path,"a") { |io| io.puts JSON.generate(row) }
        puts row.inspect
        STDOUT.flush
      end
    end
  end
end

Study.run(ARGV.fetch(0)) if $PROGRAM_NAME == __FILE__
