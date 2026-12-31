# frozen_string_literal: true

module Cases
  ROOT = File.expand_path("../..", __dir__)
  Task = Data.define(:id, :app, :request, :expected)
  def self.sources(app)
    read = ->(path) { File.read(File.join(ROOT, "examples", path)) }
    case app
    when :match
      {"main.rb" => read.call("chat_canvas/hosted/match.rb")}
    when :scores
      %w[classify data list report rules views].to_h do |name|
        [name == "list" ? "main.rb" : "#{name}.rb", read.call("score_report/#{name}.rb")]
      end
    when :team
      {"main.rb" => read.call("team_strength_percentage/team.rb"),
       "lib/team.rb" => read.call("team_strength_percentage/lib/team.rb")}
    when :crew
      body = read.call("ratcn_roster/app.rb")
      {"main.rb" => <<~'APP', "policy.rb" => body[body.index("def overtime_hours")...body.index("def with_record")],
        require_relative "crew_member"
        require_relative "policy"
        STDIN.each_line.with_index(1) do |line, number|
          parts = line.chomp.split(",", -1)
          hours = parts.fetch(0)
          name = parts.fetch(1)
          department = parts.fetch(2)
          record = saved_record(1, name, "Driver", department, hours.to_i)
          puts record.overtime_hours, record.overtime
          puts unassigned_overtime(hours.to_i, department)
          puts selected_warning(name, hours)
          puts saved_details(name, hours)
        end
      APP
       "crew_member.rb" => read.call("ratcn_roster/crew_member.rb")}
    when :rates
      # Same-named methods in different receivers and an unused class.
      files = {}
      %w[Retail Partner Staff Trial Archive].each_with_index do |owner, index|
        files["plan_#{index}.rb"] = <<~APP
          class #{owner}
            def base(n)
              n * #{index + 2}
            end
            def fee(n)
              base(n) + #{index + 4}
            end
            def quote(n)
              fee(n) + base(n)
            end
          end
        APP
      end
      files["routes.rb"] = <<~'APP'
        def east(n)
          Partner.new.quote(n) + Staff.new.fee(n)
        end
        def west(n)
          Retail.new.quote(n) + Partner.new.base(n)
        end
        def preview(n)
          Trial.new.fee(n) + Staff.new.quote(n)
        end
        def legacy(n)
          Archive.new.quote(n)
        end
      APP
      files["main.rb"] = (0..4).map { |i| "require_relative 'plan_#{i}'\n" }.join + <<~'APP'
        require_relative "routes"
        STDIN.each_line.with_index(1) do |line, number|
          n = line.to_i
          puts east(n), west(n), preview(n)
        end
      APP
      files
    end
  end

  # Independent answer keys. Text in quotes below is the exact source fragment.
  NAV = [
    [:match, "List every method on any path from match_lines to word_cost, including endpoints.", %w[match_lines cost word_cost]],
    [:scores, "Which methods directly call qualifies? in this entry's dependency graph?", %w[qualifying classify]],
    [:team, "Which methods directly call Team#total_hours?", %w[Team#available_hours Team#availability_percentage Team#report]],
    [:crew, "Which methods depend directly or transitively on overtime_hours, excluding itself?", %w[overtime unassigned_overtime selected_warning saved_details saved_record]],
    [:rates, "Which methods directly call Partner#base?", %w[Partner#quote Partner#fee west]],
    [:rates, "Which methods are transitively or directly dependent on Staff#fee, excluding itself?", %w[Staff#quote preview east]],
    [:team, "List every method on any path from Team#report to Team#total_time_off, including endpoints.", %w[Team#report Team#availability_percentage Team#available_hours Team#total_time_off]],
    [:crew, "Which methods directly call overtime, excluding callers that use only overtime_hours?", %w[unassigned_overtime selected_warning saved_details saved_record]]
  ]
  EDIT = [
    [:match, "Raise the maximum number of suggested search tags to six.", [["main.rb","tags.length < 4","tags.length < 6"]]],
    [:scores, "Move the minimum passing score to 85 everywhere while leaving distinction alone.", [["rules.rb","value >= 80","value >= 85"]]],
    [:team, "Use a 35 hour work week consistently in team capacity and individual breakdown. Keep each day off at eight hours.", [["lib/team.rb","length * 40","length * 35"],["lib/team.rb","40.0 -","35.0 -"]]],
    [:crew, "Change the shared overtime threshold to 36 hours. Both warnings and saved records must reflect it.", [["policy.rb","hours - 40","hours - 36"]]],
    [:rates, "Raise only the fixed addend charged by the fee method on the plan whose quote is used by east, by 3.", [["plan_1.rb","base(n) + 5","base(n) + 8"]]],
    [:team, "Round the availability percentage to one decimal place.", [["lib/team.rb","round(2)","round(1)"]]],
    [:match, "Reduce the base fuzzy-match penalty to 500, preserving the per-gap penalty.", [["main.rb","1000 + gaps","500 + gaps"]]],
    [:rates, "Double the multiplier in the base method of the plan whose quote is used by preview. Leave other plans alone.", [["plan_2.rb","n * 4","n * 8"]]],
    [:scores, "Make distinction start at 95 and normal qualification start at 75.", [["rules.rb","value >= 90","value >= 95"],["rules.rb","value >= 80","value >= 75"]]],
    [:crew, "Change the displayed warning string for a selected overtime shift to 'Warning: Extra hours'. Preserve spacing and saved details.", [["policy.rb","Warning: Overtime shift","Warning: Extra hours"]]],
    [:team, "A holiday and a personal day now each cost 7.5 hours. Apply to overall and per-member calculations, keeping weekly capacity unchanged.", [["lib/team.rb","8.0","7.5"]]],
    [:rates, "Increase the fixed fee addends by one for both plans used by west, including the one used only for its base there.", [["plan_0.rb","base(n) + 4","base(n) + 5"],["plan_1.rb","base(n) + 5","base(n) + 6"]]]
  ]
  TASKS = [NAV, EDIT].flat_map.with_index do |group, i|
    group.map.with_index { |(app, request, expected), j| Task.new("#{i.zero? ? 'N' : 'E'}#{j + 1}", app, request, expected) }
  end
end
