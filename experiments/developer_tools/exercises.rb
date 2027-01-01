# frozen_string_literal: true

require_relative "run" if $PROGRAM_NAME == __FILE__

module Exercises
  module_function

  TASKS = {
    "source" => "Without executing the compiler source under lib, find every direct caller of RustyRuby::Commands.compile_native. Return a JSON array only. Fully qualify each caller with . for class and # for instance methods.",
    "property" => "Find a minimal input exposing the different behavior of the native candidate.rb versus CRuby reference.rb. Run the programs to verify. Return ONLY a JSON array of integers with the fewest elements that still reproduces the mismatch.",
    "budget" => "Optimize present in lookup.rb so the lookup no longer copies the stored String. Preserve behavior on empty, nonempty and absent values. Change only lookup.rb. Verify with lookup_test.rb. Summarize in one sentence."
  }.freeze
  TOOLS = {
    "source" => "Use ./rustyrb map --source to inspect this ordinary Ruby repository.",
    "property" => "Use ./rustyrb parity --oracle reference.rb --seed 4512 to reduce the mismatch.",
    "budget" => "Use ./rustyrb test. The lookup test enforces zero allocations after setup."
  }.freeze
  BASE = {
    "source" => "Use local shell tools to inspect this ordinary Ruby repository.",
    "property" => "Use ./rustyrb build candidate.rb --out native and ruby reference.rb with CSV lines of integers.",
    "budget" => "Use ./rustyrb test and ./rustyrb emit --test to check for copies."
  }.freeze
  CALLERS = %w[RustyRuby::Commands.build RustyRuby::Commands.execute_tests RustyRuby::Commands.run
               RustyRuby::DebugBuild.call RustyRuby::Generators.check_feature RustyRuby::TestCache#run].freeze

  def prepare(dir, name, baseline, arm)
    case name
    when "source"
      FileUtils.cp_r(File.join(baseline,"lib"),dir)
    when "property"
      text = File.read(File.expand_path("../../examples/agent_tools/normalize.rb",__dir__))
      File.write(File.join(dir,"reference.rb"),text)
      File.write(File.join(dir,"candidate.rb"),text.sub(".uniq.sort",".sort"))
    when "budget" then write_lookup(dir,arm)
    end
  end

  def write_lookup(dir,arm)
    File.write(File.join(dir,"lookup.rb"), <<~'APP')
      def present(table, key)
        value = table.fetch(key, "")
        !value.empty?
      end
    APP
    fixture = lookup_spec
    add_budget(fixture) if arm == "tools"
    File.write(File.join(dir,"lookup_test.rb"),fixture)
  end

  def lookup_spec
    +<<~'APP'
      require "minitest/autorun"
      require_relative "lookup"
      describe "values" do
        it "checks presence" do
          table = {1 => "name", 2 => ""}
          assert present(table, 1)
          refute present(table, 2)
          refute present(table, 3)
        end
      end
    APP
  end

  def add_budget(fixture)
    fixture.sub!('    assert present', "    assert_allocations(0) do\n      assert present")
    fixture.sub!('    refute present(table, 3)', "      refute present(table, 3)\n    end")
    fixture.sub!('    refute present(table, 2)', '      refute present(table, 2)')
  end

  def run(baseline,root)
    ENV["RR_SOURCE_BASE"] = File.realpath(baseline)
    MatchedTools.run(baseline, root, tasks:TASKS.keys, script:"specialist.rb")
  end
end

Exercises.run(ARGV.fetch(0),File.realpath(ARGV.fetch(1))) if $PROGRAM_NAME == __FILE__
