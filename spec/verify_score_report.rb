require "fileutils"
require "open3"
require "tmpdir"
require "rbconfig"

module ScoreReportChecks
  ROOT = File.expand_path("..", __dir__)
  CLI = [RbConfig.ruby, File.join(ROOT, "bin/ruby2rust")]
  EXAMPLES = File.join(ROOT, "examples/score_report")
  SAMPLE = "Zulu,92\r\nAda & Bo,80\r\nmalformed\nMissing,\n,88\nExtra,90,extra\nIgnored,79\nZulu,90\nLast,0D85"

  def self.capture(*command, input: "")
    out, err, status = Open3.capture3(*command, stdin_data: input)
    [out, err, status.exitstatus]
  end

  def self.build(dir, source)
    target = File.join(dir, File.basename(source, ".rb"))
    out, err, status = capture(*CLI, "build", "--release", source, "--out", target)
    abort "build failed: #{out}#{err}" unless status == 0 && err.empty?
    target
  end

  def self.compare(source, target, args: [], input: "")
    ruby = capture(RbConfig.ruby, source, *args, input: input)
    native = capture(target, *args, input: input)
    abort "#{source}\nCRuby #{ruby.inspect}\nRust #{native.inspect}" unless ruby == native && ruby.last == 0
    native.first
  end

  def self.edit(file, before, after)
    contents = File.read(file)
    abort "fixture changed: #{before}" unless contents.include?(before)
    File.write(file, contents.sub(before, after))
  end

  def self.verify
    Dir.mktmpdir do |dir|
      classify = File.join(EXAMPLES, "classify.rb")
      compare(classify, build(dir, classify), args: %w[-1 79 80 89 90 +0D95 missing 9_9])
      %w[list report].each do |entry|
        source = File.join(EXAMPLES, "#{entry}.rb")
        binary = build(dir, source)
        ["", "Nobody,72\n", SAMPLE, "Only,invalid\n"].each { |input| compare(source, binary, input: input) }
      end

      # Change the input schema, score policy and row UI together, with the
      # compiler fixed. Both implementations consume the edited Ruby files.
      app = File.join(dir, "edited")
      FileUtils.cp_r(EXAMPLES, app)
      data = File.join(app, "data.rb")
      edit(data, "Data.define(:name, :value)", "Data.define(:name, :value, :team)")
      edit(data, "length != 2", "length != 3")
      edit(data, "Score.new(parts.fetch(0), value)", "Score.new(parts.fetch(0), value, parts.fetch(2))")
      edit(File.join(app, "rules.rb"), "value >= 80", "value >= 85")
      edit(File.join(app, "rules.rb"), "if value >= 90", "adjusted = value + 2\n  return \"bonus\" if adjusted >= 92\n  if value >= 85")
      views = File.join(app, "views.rb")
      edit(views, "def label(value)", "def team_name(team)\n    em { plain team }\n  end\n\n  def label(value)")
      edit(views, "plain row.name", "team_name(row.team)\n      plain row.name")
      source = File.join(app, "report.rb")
      target = build(app, source)
      output = compare(source, target, input: "Ada,90,R&D\nBob,85,Blue\nFiltered,84,Green\n")
      abort "edits did not reach HTML" unless output.include?("<em>R&amp;D</em>") && output.include?("<strong>bonus</strong>") && !output.include?("Filtered")

      edit(views, "plain team", "unknown_widget team")
      _, err, status = capture(*CLI, "emit", source)
      line = File.readlines(views).index { |l| l.include?("unknown_widget") } + 1
      abort "missing dependency diagnostic: #{err}" unless status != 0 && err.include?("#{views}:#{line}:")
    end
    puts "Rules, record list, and multi-file Phlex report match CRuby. Ruby-only policy, schema, and row helper edits passed."
  end
end

ScoreReportChecks.verify
