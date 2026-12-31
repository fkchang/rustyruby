# frozen_string_literal: true

require "open3"
require "rbconfig"
require "tmpdir"

module FailureReplay
  module_function
  SCORE = <<~'APP'
    Score = Data.define(:name, :value)
    def qualifies?(value) = value >= 75
    def qualifying(rows)
      BODY
    end
    rows = [Score.new("Ada", 75), Score.new("Bob", 91), Score.new("Ada", 84), Score.new("Cy", 50), Score.new("Bob", 80)]
    qualifying(rows).each { |row| puts row.name, row.value }
  APP
  HASH = <<~'APP'
    highest = {}
    rows.each do |row|
      next unless qualifies?(row.value)
      previous = highest[row.name]
      if previous.nil? || row.value > previous.value
        highest[row.name] = row
      end
    end
    highest.values.sort_by { |row| row.name }
  APP
  LAST = <<~'APP'
    sorted = rows.select { |row| qualifies?(row.value) }.sort_by { |row| row.name }
    highest = []
    sorted.each do |row|
      if highest.empty? || highest.last.name != row.name
        highest << row
      elsif row.value > highest.last.value
        highest.pop
        highest << row
      end
    end
    highest
  APP
  SEEN = <<~'APP'
    names = []
    highest = []
    eligible = rows.select { |row| qualifies?(row.value) }
    eligible.sort_by { |row| 0 - row.value }.each do |row|
      next if names.include?(row.name)
      names << row.name
      highest << row
    end
    highest.sort_by { |row| row.name }
  APP
  FAN = <<~'APP'
    def fan_in(callers)
      seen = []
      callers.split(",").each do |caller|
        if caller != "<entry>" && !caller.empty? && !seen.include?(caller)
          seen.push(caller)
        end
      end
      seen.length
    end
    puts fan_in("a,b,b,<entry>,a,,c"), fan_in("")
  APP
  EACH = FAN.sub('if caller !=', <<~'APP'.strip).sub('!seen.include?(caller)', '!duplicate')
    duplicate = false
    seen.each do |previous|
      if previous == caller
        duplicate = true
      end
    end
    if caller !=
  APP

  def samples
    {hash: SCORE.sub("BODY",HASH), last: SCORE.sub("BODY",LAST), include: SCORE.sub("BODY",SEEN),
     select: SCORE.sub("BODY",SEEN.sub('names.include?(row.name)','names.select { |name| name == row.name }.length > 0')),
     push: FAN, each: EACH, append: FAN.sub('seen.push(caller)','seen << caller')}
  end

  def run(cli)
    failures = []
    Dir.mktmpdir do |dir|
      samples.each do |label,src|
        file = File.join(dir,"#{label}.rb")
        File.write(file,src)
        expected, err, ok = Open3.capture3(RbConfig.ruby,file)
        raise err unless ok.success?
        actual, err, ok = Open3.capture3(RbConfig.ruby,cli,"run",file)
        passed = ok.success? && actual == expected && err.empty?
        failures << label unless passed
        puts "#{label}: #{passed ? 'pass' : [actual, err[0,550]].inspect}"
      end
    end
    failures
  end
end

if $PROGRAM_NAME == __FILE__
  failed = FailureReplay.run(ARGV.fetch(0,File.expand_path("../../bin/rustyrb", __dir__)))
  abort "Failed: #{failed.join(', ')}" unless failed.empty?
end
