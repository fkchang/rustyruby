# frozen_string_literal: true

require_relative "run"

module Grade
  module_function

  def apply(app, edits)
    files = Cases.sources(app)
    return unless edits.is_a?(Array)
    edits.each do |edit|
      return unless edit.is_a?(Array) && edit.size == 3 && edit.all?(String)
      path, old, replacement = edit
      return unless files.key?(path) && !old.empty? && files[path].include?(old)
      files[path] = files[path].gsub(old) { replacement }
    end
    files
  end

  def correct?(task, answer)
    value = JSON.parse(answer)
    if task.id.start_with?("N")
      value.is_a?(Array) && value.all?(String) && value.sort == task.expected.sort
    else
      apply(task.app, value) == apply(task.app, task.expected)
    end
  rescue JSON::ParserError, TypeError
    false
  end

  INPUT = {
    match: "\ta b c d e f g\n\ta b a c c d e f\nrpt\treport\nfoo\tfoo\nzz\txyz\n",
    scores: [74,75,79,80,84,85,89,90,94,95].map { |v| "S#{v},#{v}\n" }.join,
    crew: [35,36,37,40,41,50].map { |h| "#{h},Ada,Unassigned\n#{h},,Sales\n" }.join,
    team: "Ada\n1\ndone\n0.5\n",
    rates: "-1\n0\n1\n19\n"
  }.freeze

  def execute(dir, app, *cmd)
    out, err, status = Open3.capture3(*cmd, chdir: dir, stdin_data: INPUT.fetch(app))
    raise "#{cmd.first} failed: #{err}" unless status.success? && err.empty?
    out
  end

  # Execute only the fixed answer key. All accepted submissions produce those exact files.
  def check_keys
    Cases::TASKS.select { |task| task.id.start_with?("E") }.each do |task|
      Study.fixture(task.app) do |dir|
        File.write(File.join(dir,"team_members.csv"), "Ada\nGrace\nLinus\n") if task.app == :team
        original = execute(dir, task.app, RbConfig.ruby, "main.rb")
        apply(task.app, task.expected).each { |path, body| File.write(File.join(dir,path), body) }
        reference = execute(dir, task.app, RbConfig.ruby, "main.rb")
        raise "#{task.id} input misses change" if original == reference
        compiled = execute(dir, task.app, RbConfig.ruby, File.join(Cases::ROOT,"bin/rustyrb"), "run", "main.rb")
        raise "#{task.id} native mismatch: #{compiled} vs #{reference}" unless compiled == reference
        puts "#{task.id} changed behavior and passed native parity"
      end
    end
  end

  def read(path)
    tasks = Cases::TASKS.to_h { |t| [t.id, t] }
    rows = File.readlines(path).map do |line|
      row = JSON.parse(line, symbolize_names: true)
      row[:pass] = correct?(tasks.fetch(row[:id]), row[:answer])
      row[:tokens] = row[:input_tokens] + row[:output_tokens]
      row[:uncached] = row[:tokens] - row[:cached_input_tokens]
      row
    end
    expected = tasks.keys.product(%w[map plain])
    raise "missing or repeated pair" unless rows.map { |r| r.values_at(:id,:arm) }.sort == expected.sort
    rows
  end
end

if $PROGRAM_NAME == __FILE__
  Grade.check_keys
end
