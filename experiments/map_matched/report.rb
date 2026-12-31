# frozen_string_literal: true

require_relative "grade"

module Report
  module_function

  def intervals(rows)
    puts
    %i[seconds tokens uncached].each do |key|
      puts format("* %s 95%% paired bootstrap interval for total change [%+.1f%%, %+.1f%%]", key, *interval(rows,key))
    end
  end

  def median(values)
    ordered = values.sort
    (ordered[(ordered.length - 1) / 2] + ordered[ordered.length / 2]) / 2.0
  end

  def pairs(rows)
    rows.group_by { |r| r[:id] }.values.map do |pair|
      pair.sort_by { |r| r[:arm] == "plain" ? 0 : 1 }
    end
  end

  def change(plain, mapped)
    100.0 * (mapped.sum.to_f / plain.sum - 1)
  end

  # Resample matched tasks within task type. This estimates sensitivity to
  # the task mix, not rerun noise on the same task.
  def interval(rows, key)
    random = Random.new(4512)
    strata = pairs(rows).group_by { |plain, _| plain[:id][0] }.values
    samples = Array.new(10_000) do
      sample = strata.flat_map { |group| Array.new(group.size) { group.sample(random: random) } }
      change(*sample.transpose.map { |arm| arm.map { |r| r[key] } })
    end.sort
    samples.values_at(249, 9749)
  end

  def group(title, rows)
    plain, mapped = pairs(rows).transpose
    puts "\n## #{title}\n\n"
    puts "Passed #{plain.count { |r| r[:pass] }}/#{plain.size} without the map and #{mapped.count { |r| r[:pass] }}/#{mapped.size} with it.\n\n"
    puts "| Measure | Plain total | Map total | Change | Median paired change | Map lower |"
    puts "|---|---:|---:|---:|---:|---:|"
    %i[seconds tokens uncached input_tokens cached_input_tokens output_tokens reads].each do |key|
      a, b = [plain, mapped].map { |arm| arm.map { |r| r.fetch(key) } }
      delta = a.zip(b).map { |x,y| 100.0 * (y.to_f / x - 1) unless x.zero? }.compact
      med = delta.empty? ? "-" : format("%+.1f%%", median(delta))
      puts format("| %s | %s | %s | %+.1f%% | %s | %d |", key, a.sum.round(3), b.sum.round(3),
        change(a,b), med, a.zip(b).count { |x,y| y < x })
    end
    intervals(rows)
  end

  def by_order(rows)
    puts "\n## Order check\n\n"
    puts "| First condition | Pairs | Time change | Token change | Uncached + output change |"
    puts "|---|---:|---:|---:|---:|"
    rows.each_slice(2).group_by { |pair| pair.first[:arm] }.each do |arm, group|
      counts = pairs(group.flatten).transpose
      changes = %i[seconds tokens uncached].map do |key|
        change(*counts.map { |items| items.map { |item| item.fetch(key) } })
      end
      puts format("| %s | %d | %+.1f%% | %+.1f%% | %+.1f%% |", arm, group.length, *changes)
    end
  end

  def run(rows)
    puts "# Paired Codex results\n\n"
    puts format("Map generation and prompt preparation took %.3f seconds total across 20 mapped runs, included below.", rows.select { |r| r[:arm] == "map" }.sum { |r| r[:prep] }.to_f)
    group("All tasks", rows)
    group("Navigation", rows.select { |r| r[:id].start_with?("N") })
    group("Edits", rows.select { |r| r[:id].start_with?("E") })
    by_order(rows)
    puts "\n## Per task\n\nPairs are plain / map. See [task definitions](cases.rb) and [protocol](README.md).\n\n"
    puts "| ID | First | Seconds | Tokens | Uncached + output | Shell calls | Correct |"
    puts "|---|---|---:|---:|---:|---:|---|"
    pairs(rows).each do |a,b|
      values = %i[seconds tokens uncached reads pass].map { |key| [a[key],b[key]].join(" / ") }
      puts "| #{a[:id]} | #{rows.find { |r| r[:id] == a[:id] }[:arm]} | #{values.join(' | ')} |"
    end
  end
end

Report.run(Grade.read(ARGV.fetch(0))) if $PROGRAM_NAME == __FILE__
