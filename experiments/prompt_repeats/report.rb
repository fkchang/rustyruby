# frozen_string_literal: true

require_relative "run"

module PrefixReport
  module_function

  def metrics(row)
    fresh = row.fetch(:input_tokens) - row.fetch(:cached_input_tokens)
    valid = row[:checks].last&.fetch(:pass) && row[:pass] && row.dig(:suite,:pass)
    {seconds: row.fetch(:seconds), uncached: fresh + row[:output_tokens], fresh: fresh,
     output: row[:output_tokens], tokens: row[:input_tokens]+row[:output_tokens],
     calls: row[:commands], errors: row[:compile_failures], passed: valid ? 1 : 0}
  end

  def pairs(rows)
    expected = (1..RepeatedStudy::ROUNDS).to_a.product(Tasks::ALL.map { |task| task.app.to_s })
    grouped = rows.group_by { |r| r.values_at(:round,:app) }
    raise "unexpected tasks" unless grouped.keys.sort == expected.sort
    expected.map do |round, app|
      group = grouped.fetch([round,app]).sort_by { |r| r[:condition] }
      raise "missing or duplicate condition" unless group.map { |r| r[:condition] } == %w[baseline stable]
      [round,app,*group.map { |row| metrics(row) }]
    end
  end

  def change(a,b)
    a.zero? ? "—" : format("%+.1f%%", 100.0*(b.to_f/a-1))
  end

  def totals(group, key)
    [2,3].map { |i| group.sum { |pair| pair[i][key] }.round(3) }
  end

  def header(labels)
    puts "\n| #{labels.join(' | ')} |", "|#{'---|' * labels.size}"
  end

  def summary(group)
    header(["Measure","Previous","Stable","Change","Lower with stable"])
    group.first[2].each_key do |key|
      a,b = totals(group,key)
      lower = group.count { |_,_,old,new| new[key] < old[key] }
      puts "| #{key} | #{a} | #{b} | #{change(a,b)} | #{lower}/#{group.size} |"
    end
  end

  def breakdown(groups,label)
    header([label,"Uncached old / new","Change","Seconds old / new","Tokens old / new","Compile failures","Passed"])
    groups.each do |id,group|
      values = %i[uncached seconds tokens errors passed].map { |key| totals(group,key).join(" / ") }
      puts "| #{id} | #{values.shift} | #{change(*totals(group,:uncached))} | #{values.join(' | ')} |"
    end
  end

  def run(path)
    rows = File.readlines(path).map { |line| JSON.parse(line,symbolize_names:true) }
    all = pairs(rows)
    puts "# Three matched rounds\n\n[Protocol](README.md) · [Session counts](results.jsonl)"
    puts "\nFresh counts input after subtracting cached input. Uncached adds output. Lower times and usage are better."
    summary(all)
    puts "\n## By round"
    breakdown(all.group_by(&:first),"Round")
    puts "\n## By task"
    breakdown(all.group_by { |pair| pair[1] },"Task")
    puts "\n## Each pair"
    breakdown(all.group_by { |r,app,*| "#{r} #{app}" },"Pair")
  end
end

PrefixReport.run(ARGV.fetch(0)) if $PROGRAM_NAME == __FILE__
