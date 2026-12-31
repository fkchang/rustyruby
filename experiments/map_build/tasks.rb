# frozen_string_literal: true

require_relative "../map_matched/cases"
require "json"
require "open3"

module Tasks
  CLI = File.join(Cases::ROOT, "bin/rustyrb")
  Task = Data.define(:app, :focus, :request)
  ALL = [
    Task.new(:rates, "east", "Introduce a shared helper for a volume credit, zero through 10 units then 2 per unit above 10, capped at 30. Subtract it once each from east and preview after combining plans. Leave west unchanged. Additionally waive Partner's fixed fee for zero units only. Preserve output order."),
    Task.new(:scores, "qualifying", "Trim surrounding whitespace from names before validation. Ignore blank names with the existing warning. Keep only each trimmed name's highest score, case sensitive. Qualify from 75, label 75..79 'provisional', retain current labels above that. Print qualified rows alphabetically as before."),
    Task.new(:match, "cost", "Make nonblank search case insensitive for ASCII. Ignore repeated query terms after normalization. A leading minus on a term of length > 1 excludes candidates containing its literal suffix (not fuzzy). Otherwise preserve exact, fuzzy, miss and blank-query tag behavior."),
    Task.new(:crew, "overtime_hours", "Replace overtime rules with 36 regular hours, next four at one extra unit per hour, hours past 40 worth two extra units each. Report those extra units everywhere overtime hours were shown. Active warnings for shifts over 40 become 'Warning: Double time'. Preserve ordinary overtime warnings for 37..40 and all other formatting."),
    Task.new(:team, "Team#available_hours", "Clamp each member's personal days off to [0,5], count only known members, and never allow negative remaining hours after holidays. Team availability must sum the capped individual hours. Keep 40-hour weeks. If total capacity is zero report availability 0.0. Keep the output format."),
    Task.new(:index, "render_index", "Add a directory filter and a minimum fan-in filter to the method index. First input line now has directory and minimum separated by a tab. A dash means all directories. Include descendants with directory boundaries, exclude <entry> from fan-in, and count each real caller once. Preserve input order. Print ID, a space, file:line, a space and the fan-in number for matching rows only.")
  ].freeze

  def self.rate_cases(hidden)
    nums = hidden ? [-1,1,9,12,24,25,27,500] : [0,10,11,30]
    out = nums.flat_map do |n|
      credit = [[(n - 10) * 2, 0].max, 30].min
      [10*n + (n.zero? ? 0 : 5) + 6 - credit, 7*n+4, 13*n+13-credit]
    end
    [[nums.join("\n")+"\n",out.join("\n")+"\n",""]]
  end

  def self.score_cases(hidden)
    hidden ? [[" X ,74\nX,75\nJoe,90\nJoe,95\nJoe,91\nx,80\nZ,79\n","Joe: 95 (distinction)\nX: 75 (provisional)\nZ: 79 (provisional)\nx: 80 (qualified)\n",""],
              ["  ,1\nA,bad\nz,74\n","","line 1: invalid row\nline 2: invalid score\n"]] :
      [[" Ada ,76\nBob,81\nBob,78\n  ,90\nC,72\n","Ada: 76 (provisional)\nBob: 81 (qualified)\n","line 4: invalid row\n"]]
  end

  def self.search_cases(hidden)
    hidden ? [["-ab\taXb\n-A\tcat\nabc -no\tABC now\nfoo foo\tfoo\nx\ty\n-\t-\n\tRed red Red blue\n","0\n-1\n-1\n0\n-1\n0\nRed red blue\n",""]] :
      [["RPT rpt\tReport\na -bad\tA BAD\n-ab\tapple\n\ta b a c\n","1003\n-1\n0\na b c\n",""]]
  end

  def self.crew_cases(hidden)
    hours = hidden ? [0,35,37,39,42,60] : [36,38,40,41]
    input = +""
    output = +""
    hours.each do |n|
      name = n == 60 ? "" : "Ada"
      department = n == 42 ? "sales" : " Unassigned "
      input << "#{n},#{name},#{department}\n"
      units = [n-36,0].max + [n-40,0].max
      warn = n > 40 ? "Warning: Double time" : "Warning: Overtime shift"
      warn = "" if name.empty? || n <= 36
      details = name.empty? ? "Saved details" : "Saved details  Overtime hours: #{units}  Overtime: #{n>36}"
      output << [units,n>36,n>36 && n!=42,warn,details].join("\n")+"\n"
    end
    [[input,output,""]]
  end

  def self.team_cases(hidden)
    examples = hidden ? [[[],[],0], [%w[A B C],[["A",4.75],["B",0.5],["C",2]],1], [%w[Ada],[],6]] :
      [[%w[Ada Bob],[["Ada",7],["Bob",-1],["Ghost",2]],1]]
    examples.map do |names,days,holidays|
      hours = names.map { |name| [40.0 - (days.to_h.fetch(name,0).clamp(0,5)+holidays)*8.0,0.0].max }
      total = 40*names.size
      percent = total.zero? ? 0.0 : (hours.sum/total*100).round(2)
      output = ["Enter the name of the team member taking time off (or 'done' to finish):"]
      days.each { |name,_| output << "Enter the number of days off for #{name}:" << "Enter the name of the next team member taking time off (or 'done' to finish):" }
      output += ["Enter the number of holiday days off:","Total hours:     #{total} hours","Available hours: #{hours.sum(0.0)} hours","Availability:    #{percent}","Breakdown:"]
      names.zip(hours).each { |name,h| output << "#{name.rjust(names.map(&:length).max+4)}: #{h} hours" }
      [[*days.flatten,"done",holidays].join("\n")+"\n",output.join("\n")+"\n","",names.join("\n")]
    end
  end

  def self.index_cases(hidden)
    out, err, ok = Open3.capture3(RbConfig.ruby, CLI, "map", "--json", File.join(Cases::ROOT,"examples/team_strength_percentage/team.rb"))
    raise err unless ok.success?
    rows = JSON.parse(out).fetch("methods").map { |m| m.values_at("id","file","line","callers") }
    rows += [["Test","lib/sub/a.rb",3,%w[aa aa bb]],["Other","library/a.rb",1,%w[aa bb]]]
    (hidden ? [["-",0],["lib/sub",1],["lib",3],["other",1]] : [["lib",2]]).map do |dir,min|
      input = ["#{dir}\t#{min}"]
      output = +""
      rows.each do |id,file,line,callers|
        input << [id,file,line,callers.join(",")].join("\t")
        count = (callers.uniq - ["<entry>"]).size
        output << "#{id} #{file}:#{line} #{count}\n" if count >= min && (dir == "-" || file.start_with?(dir+"/"))
      end
      [input.join("\n")+"\n",output,""]
    end
  end

  def self.files(app)
    return Cases.sources(app) unless app == :index
    {"main.rb" => <<~'APP', "display.rb" => <<~'LIB'}
      require_relative "display"

      def render_index
        STDIN.each_line.with_index(1) do |line, number|
          parts = line.chomp.split("\t", -1)
          puts display_row(parts)
        end
        0
      end
      render_index
    APP
      # One row per method from rustyrb map --json. TSV fields:
      # ID, file, line, comma-separated callers (possibly empty).
      def source_location(fields)
        fields.fetch(1) + ":" + fields.fetch(2)
      end

      def display_row(fields)
        fields.fetch(0) + " " + source_location(fields)
      end
    LIB
  end

  def self.input(app, hidden)
    case app
    when :rates
      rate_cases(hidden)
    when :scores
      score_cases(hidden)
    when :match
      search_cases(hidden)
    when :crew
      crew_cases(hidden)
    when :team
      team_cases(hidden)
    when :index
      index_cases(hidden)
    end
  end
end
