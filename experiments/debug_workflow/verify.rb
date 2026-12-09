require "fileutils"
require "json"
require "open3"
require "rbconfig"
require "tmpdir"

module DebugWorkflowChecks
  ROOT = File.expand_path("../..", __dir__)
  CLI = [RbConfig.ruby, File.join(ROOT, "bin/ruby2rust")]

  def self.capture(*command, success: true)
    out, err, status = Open3.capture3([command.first, command.first], *command.drop(1))
    raise "#{command.inspect}\n#{out}#{err}" unless status.success? == success
    out + err
  end

  def self.includes(output, *expected)
    expected.each { |text| raise "missing #{text.inspect}:\n#{output}" unless output.include?(text) }
  end

  def self.debug(build, commands, success: true)
    capture("lldb", "--batch", "-s", File.join(build, "debug.lldb"),
            *commands.flat_map { |command| ["-o", command] }, success: success)
  end

  def self.verify
    Dir.mktmpdir("ruby2rust-debug-check-") do |dir|
      dir = File.realpath(dir)
      app = File.join(dir, "app with spaces")
      FileUtils.cp_r(File.join(ROOT, "experiments/debug_workflow"), app)
      main = File.join(app, "main.rb")
      rules = File.join(app, "rules.rb")
      test = File.join(app, "test/rules_test.rb")
      build = File.join(dir, "debug app")
      capture(*CLI, "debug-build", main, "--out", build)
      includes(capture(RbConfig.ruby, main), "30")
      includes(capture(File.join(build, "program")), "30")
      includes(capture(RbConfig.ruby, test), "0 failures")
      includes(capture(*CLI, "test", test), "2 examples, 0 failures")
      includes(capture(*CLI, "debug-build", main, "--out", build, success: false), "File exists")

      output = debug(build, ["rb-break rules.rb:7", "rb-run", "rb-locals score",
                             "rb-step", "rb-locals score", "rb-next", "rb-next", "rb-locals adjusted", "rb-continue"])
      includes(output, "Ruby #{rules}:7", "Ruby #{rules}:2", "Ruby #{rules}:8",
               "score = 12", "adjusted = 15", "Process exited: 0")
      puts "Ruby breakpoint, helper step-in, step-over, locals, and native execution passed."

      File.write(test, File.read(test).sub("assert_equal 30", "assert_equal 99"))
      includes(capture(*CLI, "test", test, success: false), "#{test}:6", "FAILED")
      tests = File.join(dir, "debug tests")
      capture(*CLI, "debug-build", "--test", test, "--out", tests)
      output = debug(tests, ["rb-break rules_test.rb:6", "rb-run RulesTest__test_adjusted_score --exact --nocapture",
                             "rb-step", "rb-locals score", "breakpoint disable", "rb-continue"])
      includes(output, "Ruby #{test}:6", "score = 12", "#{test}:6", "FAILED", "Process exited: 101")
      puts "Selected failing native test stopped at its Ruby assertion and entered the helper."

      includes(debug(build, ["rb-break rules.rb:99"], success: false), "no executable location")
      File.write(rules, File.read(rules).sub("score + 3", "score + 4"))
      includes(debug(build, [], success: false), "stale debug build", rules)
      puts "Stale source and unmapped breakpoint checks passed."
    end
  end
end

DebugWorkflowChecks.verify
