# frozen_string_literal: true

require_relative "run"
require_relative "exercises"

module GradeTools
  module_function

  # An agent can print a fixture without a trailing newline before it runs
  # ./check. Repair diagnostics can also precede the CLI error prefix.
  def tally(dir, row)
    events = File.readlines(dir+".events").map { |line| JSON.parse(line) }
    logs = events.filter_map do |event|
      item = event["item"]
      next unless event["type"] == "item.completed" && item["type"] == "command_execution"
      item["aggregated_output"] if item["command"].include?("./check")
    end
    row["failures"] = logs.sum { |log| log.scan(/compile failed: (?!#)/).size }
    row["behavior_failures"] = logs.sum { |log| log.scan(/test failed (?:Ruby|native):/).size }
    row
  end

  def application(compiler, dir, task)
    grader = File.join(Cases::ROOT,"experiments/catalog_feedback/grade.rb")
    out, err, status = Open3.capture3(RbConfig.ruby,grader,"--session",compiler,dir,task)
    raise err unless status.success?
    row = tally(dir, JSON.parse(out))
    row["correct"] = !!(row["public"] && row["pass"] && row.dig("suite","pass"))
    row
  end

  def answer(dir)
    JSON.parse(File.read(dir+".answer"))
  rescue JSON::ParserError
    nil
  end

  def property(dir, reference)
    items = answer(dir)
    return false unless items.is_a?(Array) && items.size == 2 && items.uniq.size == 1
    return false unless items.all? { |v| v.is_a?(Integer) && (-2**63...2**63).cover?(v) }
    Dir.mktmpdir do |tmp|
      Exercises.prepare(tmp,"property",reference,"tools")
      check_witness(tmp,items)
    end
  end

  def check_witness(tmp,items)
    ref = File.join(tmp,"reference.rb")
    candidate = File.join(tmp,"candidate.rb")
    binary = File.join(tmp,"native")
    _,err,status = Open3.capture3(RbConfig.ruby,Tasks::CLI,"build",candidate,"--out",binary)
    raise err unless status.success?
    [items,items.take(1),[]].map do |values|
      input = values.join(",")+"\n"
      a,_,s = Open3.capture3(RbConfig.ruby,ref,stdin_data:input)
      b,_,t = Open3.capture3(binary,stdin_data:input)
      raise "witness failed to run" unless s.success? && t.success?
      a != b
    end == [true,false,false]
  end

  def budget(dir)
    Dir.mktmpdir do |tmp|
      Exercises.write_lookup(tmp,"tools")
      FileUtils.cp(File.join(dir,"lookup.rb"),tmp)
      file = File.join(tmp,"lookup_test.rb")
      hidden = File.read(file).gsub("name","東京").gsub(/\b1\b/,"-13").gsub(/\b2\b/,"54")
      File.write(File.join(tmp,"hidden_test.rb"),hidden)
      out, _, status = Open3.capture3(RbConfig.ruby,Tasks::CLI,"test",tmp)
      status.success? && out.scan("allocations: 0").size == 2
    end
  end

  def exercise(dir,task,reference)
    row = JSON.parse(File.read(dir+".json"))
    row["correct"] = case task
    when "source"
      ids = answer(dir)
      ids.is_a?(Array) && ids.all?(String) && ids.sort == Exercises::CALLERS.sort
    when "property" then property(dir,reference)
    when "budget" then budget(dir)
    end
    row
  end

  def grade(root,reference,name,round,arm)
    dir = File.join(root,"#{round}-#{name}-#{arm}")
    return exercise(dir,name,reference) if Exercises::TASKS.key?(name)
    application(arm == "base" ? reference : Cases::ROOT,dir,name.delete_prefix("seed-"))
  end

  def run(reference,root)
    names = MatchedTools.names + Exercises::TASKS.keys
    1.upto(MatchedTools::ROUNDS) do |round|
      names.each do |name|
        pair = %w[base tools].map { |arm| Thread.new { grade(root,reference,name,round,arm) } }
        pair.each { |thread| puts JSON.generate(thread.value) }
        STDOUT.flush
      end
    end
  end
end

GradeTools.run(*ARGV.map { |path| File.realpath(path) }) if $PROGRAM_NAME == __FILE__
