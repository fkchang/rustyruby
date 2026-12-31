# frozen_string_literal: true

require "json"

module CacheReport
  module_function

  def details(rows)
    puts "| Task | Mode | Seconds | Uncached | Attempts | Reused on last check | Public | Held-out | Full replay | Cached replay |",
      "|---|---|---:|---:|---:|---:|---|---|---|---|"
    rows.each do |row|
      last = row[:checks].last || {}
      puts "| #{[row[:app],row[:mode],row[:seconds],totals([row])[:uncached],row[:checks].size,last[:reused],last[:pass],row[:pass],
        row[:replay][:full][:pass],row[:replay][:cached][:pass]].join(' | ')} |"
    end
  end

  def totals(rows)
    {seconds:rows.sum { |r| r[:seconds] }.round(3),
     tokens:rows.sum { |r| r[:input_tokens] + r[:output_tokens] },
     fresh:rows.sum { |r| r[:input_tokens] - r[:cached_input_tokens] },
     output:rows.sum { |r| r[:output_tokens] },
     uncached:rows.sum { |r| r[:input_tokens] - r[:cached_input_tokens] + r[:output_tokens] },
     commands:rows.sum { |r| r[:commands] }}
  end

  def change(a,b)
    format("%+.1f%%",100*(b.to_f/a-1))
  end

  def run(path)
    rows = File.readlines(path).map { |l| JSON.parse(l,symbolize_names:true) }
    groups = rows.group_by { |r| r[:app] }
    raise "missing pair" unless groups.size == 6 && groups.values.all? { |g| g.map { |r| r[:mode] } == %w[full cached] }
    puts "# Matched agent sessions\n\n[Protocol](README.md) · [Raw counts](results.jsonl)\n\n"
    full, cached = groups.values.transpose.map { |arm| totals(arm) }
    puts "| Agent measure | Full | Cached | Change |","|---|---:|---:|---:|"
    full.each { |k,v| puts "| #{k} | #{v} | #{cached[k]} | #{change(v,cached[k])} |" }
    puts "\nFresh counts input less cached input. Uncached adds output to fresh input. Times exclude the initial suite run.\n\n"
    details(rows)
    puts "\n## Same-source replay\n\n"
    a,b = %i[full cached].map { |arm| rows.sum { |r| r[:replay][arm][:seconds] }.round(3) }
    hits = rows.sum { |r| r[:replay][:cached][:reused] }
    puts "Total native regression time across 12 final source trees was #{a} s full and #{b} s cached (#{change(a,b)}). " \
      "Cached runs reused #{hits} of #{rows.size*15} examples. Each run followed a baseline suite on the original code."
  end
end

CacheReport.run(ARGV.fetch(0)) if $PROGRAM_NAME == __FILE__
