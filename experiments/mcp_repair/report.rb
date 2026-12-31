# frozen_string_literal: true

require_relative "run"

module TrialReport
  MODES = RepairTrial::ARMS + ["integrated"]
  module_function

  def valid(row)
    row[:public] && row[:pass] && row.dig(:suite,:pass)
  end

  def summarize(rows)
    {calls:rows.sum { |r| r[:model_calls] },
     seconds:rows.sum { |r| r[:seconds] }.round(3),
     uncached:rows.sum { |r| r[:input_tokens] - r[:cached_input_tokens] + r[:output_tokens] },
     fresh:rows.sum { |r| r[:input_tokens] - r[:cached_input_tokens] },
     output:rows.sum { |r| r[:output_tokens] },
     total:rows.sum { |r| r[:input_tokens] + r[:output_tokens] },
     shell:rows.sum { |r| r[:commands] },
     mcp:rows.sum { |r| r[:mcp] },
     applied:rows.count { |r| r[:applied] },
     passed:rows.count { |r| valid(r) }}
  end

  def header(fields)
    puts "\n| #{fields.join(' | ')} |","|#{'---|'*fields.size}"
  end

  def section(title,rows)
    puts "\n## #{title}"
    totals = MODES.to_h { |arm| [arm,summarize(rows.select { |r| r[:arm]==arm })] }
    header(["Workflow",*totals["plain"].keys])
    totals.each { |arm,t| puts "| #{arm} | #{t.values.join(' | ')} |" }
    header(["Comparison","Calls","Time","Uncached","Total tokens"])
    [%w[cli plain],%w[mcp plain],%w[mcp cli],%w[integrated plain]].each do |a,b|
      changes = %i[calls seconds uncached total].map { |key| format("%+.1f%%",100*(totals[a][key].to_f/totals[b][key]-1)) }
      puts "| #{a} vs #{b} | #{changes.join(' | ')} |"
    end
  end

  def run(path)
    rows = File.readlines(path).map { |l| JSON.parse(l,symbolize_names:true) }
    keys = RepairTrial.requests.flat_map { |task,seed| MODES.map { |arm| [task.app.to_s,seed,arm] } }
    raise "missing or duplicate trial" unless rows.map { |r| r.values_at(:app,:seeded,:arm) }.tally == keys.tally
    puts "# CLI and MCP results\n\n[Protocol](README.md) · [Numeric receipts](results.jsonl)"
    puts "\nCalls count completed model responses. Fresh input excludes cached input. Uncached adds output to fresh input. Applied counts sessions with recorded repair writes."
    section("Six ordinary tasks", rows.reject { |r| r[:seeded] })
    section("Three compatibility tasks", rows.select { |r| r[:seeded] })
    section("All nine tasks",rows)
    puts "\n## Individual runs"
    header(["Task","Workflow","Calls","Seconds","Uncached","Shell","MCP","Help","Applied","Passed"])
    rows.each do |row|
      label = (row[:seeded] ? "seed-" : "") + row[:app]
      t = summarize([row])
      puts "| #{[label,row[:arm],*t.values_at(:calls,:seconds,:uncached,:shell,:mcp),row[:help],row[:applied],valid(row)].join(' | ')} |"
    end
  end
end

TrialReport.run(ARGV.fetch(0)) if $PROGRAM_NAME == __FILE__
