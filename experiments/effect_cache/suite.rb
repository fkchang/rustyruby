# frozen_string_literal: true

require_relative "../map_build/run"

module RegressionSuite
  module_function
  # Preserve the six requests, with entry points separated from testable helpers.
  def files(app)
    files = Tasks.files(app)
    if app == :match
      files["search.rb"] = files["main.rb"].split("def match_lines").first
      files["main.rb"] = "require_relative 'search'\n" + files["main.rb"].delete_prefix(files["search.rb"])
    end
    files
  end

  RULES = {
    rates: [%w[plan_0 plan_1 plan_2 plan_3 plan_4 routes],
            ["assert_equal 18, west(2)", "assert_equal 31, east(2)", "assert_equal 39, preview(2)"]],
    scores: [%w[rules], ['assert_equal "distinction", classify(95)', 'assert_equal "qualified", classify(82)', 'refute qualifies?(70)']],
    match: [%w[search], ['assert_equal 0, cost("abc", "abc")', 'assert_equal 1003, word_cost("rpt", "report")', 'assert_equal -1, cost("zz", "abc")']],
    crew: [%w[policy], ['assert_equal 0, overtime_hours(32)', 'refute overtime(30)', 'assert unassigned_overtime(50, "unassigned")']],
    team: [%w[lib/team], ['leave = Hash.new(0.0); leave["Ada"] = 0.0; team = Team.new(["Ada"], leave, 0.0); assert_equal 40, team.total_hours',
      'leave = Hash.new(0.0); leave["Ada"] = 0.0; team = Team.new(["Ada"], leave, 1.0); assert_equal 32.0, team.available_hours']],
    index: [%w[display], ['assert_equal "lib/a.rb:8", source_location(["x", "lib/a.rb", "8", ""])']]
  }.freeze

  def prepare(dir)
    FileUtils.mkdir_p(File.join(dir, "test"))
    RULES.each do |app, (imports, assertions)|
      files(app).each do |name, source|
        path = File.join(dir, app.to_s, name)
        FileUtils.mkdir_p(File.dirname(path))
        File.write(path, source)
      end
      spec = ["require 'minitest/autorun'"]
      imports.each { |file| spec << "require_relative '../#{app}/#{file}'" }
      spec << "describe '#{app}' do"
      assertions.each_with_index { |line,i| spec << "  it('case #{i+1}') { #{line} }" }
      File.write(File.join(dir, "test", "#{app}_spec.rb"), (spec << "end").join("\n")+"\n")
    end
  end
end
