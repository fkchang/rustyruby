# frozen_string_literal: true

require "json"

module BuildReport
  module_function

  ARMS = %w[plain full compact focus].freeze
  METRICS = %i[seconds tokens fresh output_tokens uncached commands].freeze

  def compare(totals)
    %w[plain full].each do |base|
      puts "## Change from #{base}\n\n"
      table(%w[Condition Seconds Tokens Fresh Output Uncached Commands],totals.except(base).map do |arm,t|
        [arm,*METRICS.map { |k| delta(t[k],totals[base][k]) }]
      end)
    end
  end

  def measure(row)
    row[:tokens] = row.fetch(:input_tokens) + row.fetch(:output_tokens)
    row[:fresh] = row[:input_tokens] - row.fetch(:cached_input_tokens)
    row[:uncached] = row[:fresh] + row[:output_tokens]
    row[:first] = row[:checks].first == "PASS Ruby and compiled"
    row[:public] = row[:checks].last == "PASS Ruby and compiled"
    row
  end

  def summarize(group)
    totals = METRICS.to_h { |key| [key,group.sum { |r| r.fetch(key) }.round(3)] }
    %i[first public pass].each { |k| totals[k] = group.count { |r| r[k] } }
    totals
  end

  def delta(row, base)
    format("%+.1f%%",100.0*(row.to_f/base-1))
  end

  def table(header, rows, last: false)
    puts "| #{header.join(' | ')} |", "|#{'---|' * header.size}"
    rows.each { |row| puts "| #{row.join(' | ')} |" }
    puts unless last
  end

  def run(path)
    rows = File.readlines(path).map { |l| measure(JSON.parse(l,symbolize_names: true)) }
    groups = rows.group_by { |r| r[:app] }
    raise "incomplete" unless groups.size == 6 && groups.values.all? { |g| g.map { |r| r[:arm] } == ARMS }
    totals = rows.group_by { |r| r[:arm] }.transform_values { |g| summarize(g) }
    puts "# Build and repair results\n\n[Protocol and limitations](README.md) · [Session counts](results.jsonl)\n\n"
    puts "Fresh means uncached input. Uncached includes output. First and public count visible checks. Final counts clean replays with held-out tests.\n\n"
    table(%w[Condition Seconds Tokens Fresh Output Uncached Commands First Public Final], totals.map { |arm,total| [arm,*total.values] })
    compare(totals)
    puts "## Individual runs\n\nTimes include preparing initial context and all agent commands. The harness counts command events, including shell pipelines as one.\n\n"
    table(%w[Task Condition Bytes Seconds Tokens Fresh Output Commands Checks Final],rows.map do |r|
      checks = r[:checks].map { |c| c == "PASS Ruby and compiled" ? "pass" : c }.join(", ")
      [*r.values_at(:app,:arm,:context_bytes,:seconds,:tokens,:fresh,:output_tokens,:commands),checks,r[:pass]]
    end, last: true)
  end
end

BuildReport.run(ARGV.fetch(0)) if $PROGRAM_NAME == __FILE__
