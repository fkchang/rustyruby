# frozen_string_literal: true

require_relative "grade"

module DeveloperToolsReport
  module_function

  def key(row)
    row[:seeded] ? "seed-#{row[:app]}" : row[:app]
  end

  def read(path)
    rows = File.readlines(path).map { |line| JSON.parse(line, symbolize_names:true) }
    actual = rows.map { |r| [r[:round],key(r),r[:arm]] }
    expected = (1..MatchedTools::ROUNDS).to_a.product(MatchedTools.names+Exercises::TASKS.keys,%w[base tools])
    raise "missing or duplicate sessions" unless actual.sort == expected.sort
    rows.each do |row|
      row[:fresh] = row.fetch(:input_tokens)-row.fetch(:cached_input_tokens)
      row[:uncached] = row[:fresh]+row.fetch(:output_tokens)
      row[:total] = row[:input_tokens]+row[:output_tokens]
    end
  end

  def totals(rows,metric)
    %w[base tools].map do |arm|
      rows.select { |r| r[:arm]==arm }.sum { |row| row.fetch(metric) }.round(3)
    end
  end

  def change(a,b)
    a.zero? ? "—" : format("%+.1f%%",100.0*(b.to_f/a-1))
  end

  def group(rows,title)
    puts "\n## #{title}\n\n"
    puts "| Measure | Main | Candidate | Change |","|---|---:|---:|---:|"
    metrics = %i[model_calls seconds fresh output_tokens uncached total commands]
    metrics.concat(%i[failures behavior_failures]) if rows.all? { |r| r.key?(:failures) }
    metrics.each do |metric|
      a,b = totals(rows,metric)
      puts "| #{metric} | #{a} | #{b} | #{change(a,b)} |"
    end
    summary = %w[base tools].map { |arm| rows.count { |r| r[:arm]==arm && r[:correct] } }
    puts "| passed | #{summary.join(' | ')} | — |"
  end

  def breakdown(rows)
    puts "\n## By request\n\nMain / candidate. Each task appears twice per workflow.\n\n"
    puts "| Request | Calls | Seconds | Uncached | Failures | Passed |","|---|---:|---:|---:|---:|---:|"
    rows.group_by { |r| key(r) }.each do |name,group|
      values = %i[model_calls seconds uncached].map { |metric| totals(group,metric).join(" / ") }
      values << (group.first.key?(:failures) ? totals(group,:failures).join(" / ") : "—")
      values << %w[base tools].map { |arm| group.count { |r| r[:arm]==arm && r[:correct] } }.join(" / ")
      puts "| #{name} | #{values.join(' | ')} |"
    end
  end

  def run(path)
    rows = read(path)
    special, apps = rows.partition { |r| Exercises::TASKS.key?(r[:app]) }
    puts "# Matched developer tools study\n\n[Protocol](README.md) · [Receipts](results.jsonl)"
    puts "\nFresh excludes cached input. Uncached adds output. Calls count completed model responses."
    group(apps,"All application requests")
    group(apps.reject { |r| r[:seeded] },"Ordinary edits")
    group(apps.select { |r| r[:seeded] },"Compatibility probes")
    group(special,"Targeted exercises")
    breakdown(rows)
    puts "\n## Repetitions"
    apps.group_by { |r| r[:round] }.each { |round,g| group(g,"Application round #{round}") }
  end
end

DeveloperToolsReport.run(ARGV.fetch(0)) if $PROGRAM_NAME == __FILE__
