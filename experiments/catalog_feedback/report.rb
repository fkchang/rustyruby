# frozen_string_literal: true

require "json"

module CatalogReport
  module_function

  def totals(rows)
    input = rows.sum { |r| r[:input_tokens] }
    fresh = input - rows.sum { |r| r[:cached_input_tokens] }
    output = rows.sum { |r| r[:output_tokens] }
    {seconds: rows.sum { |r| r[:seconds] }.round(3),
     compile_failures: rows.sum { |r| r[:compile_failures] },
     tokens: input + output, fresh: fresh, output: output, uncached: fresh + output,
     commands: rows.sum { |r| r[:commands] }}
  end

  def summary(pairs)
    old, current = pairs.transpose.map { |rows| totals(rows) }
    puts "| Metric | Old | New | Change |", "|---|---:|---:|---:|"
    old.each do |key,value|
      delta = value.zero? ? "—" : format("%+.1f%%",100*(current[key].to_f/value-1))
      puts "| #{key} | #{value} | #{current[key]} | #{delta} |"
    end
  end

  def run(path)
    rows = File.readlines(path).map { |line| JSON.parse(line, symbolize_names:true) }
    groups = rows.group_by { |row| row[:app] }
    raise "incomplete" unless groups.size == 6 && groups.values.all? { |g| g.map { |r| r[:condition] } == %w[old new] }
    puts "# Compiler feedback experiment\n\n[Protocol](README.md) · [Session counts](results.jsonl)\n\n"
    puts "Fresh is input minus cached input. Uncached adds output to fresh input. Times are session seconds.\n\n"
    summary(groups.values)
    puts "\n## Tasks with catalog notes\n\n"
    summary(groups.values_at("scores","match","index"))
    puts "\n## Pairs\n\nEach cell shows old / new. Pass requires a successful visible check, clean withheld replay and uncached suite.\n\n"
    puts "| Task | Compile failures | Seconds | Tokens | Uncached | Pass |","|---|---:|---:|---:|---:|---|"
    groups.each do |app,pair|
      cells = %i[compile_failures seconds tokens uncached].map { |k| pair.map { |r| totals([r])[k] }.join(" / ") }
      passed = pair.map { |r| r[:checks].last&.fetch(:pass) && r[:pass] && r[:suite][:pass] }
      puts "| #{app} | #{cells.join(' | ')} | #{passed.join(' / ')} |"
    end
  end
end

CatalogReport.run(ARGV.fetch(0)) if $PROGRAM_NAME == __FILE__
