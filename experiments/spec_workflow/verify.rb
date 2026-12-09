require "fileutils"
require "open3"
require "rbconfig"
require "tmpdir"

module SpecWorkflowChecks
  ROOT = File.expand_path("../..", __dir__)
  CLI = [RbConfig.ruby, File.join(ROOT, "bin/ruby2rust")]

  def self.capture(*command, success: true)
    out, err, status = Open3.capture3([command.first, command.first], *command.drop(1))
    raise "unexpected exit #{status.exitstatus}: #{command.inspect}\n#{out}#{err}" unless status.success? == success
    out + err
  end

  def self.includes(output, *texts)
    texts.each { |text| raise "missing #{text.inspect}\n#{output}" unless output.include?(text) }
  end

  def self.specs(path, *options, success: true)
    capture(*CLI, "test", "--format", "documentation", *options, path, success: success)
  end

  def self.verify
    Dir.mktmpdir("ruby2rust-spec-") do |directory|
      app = File.join(directory, "spec app with spaces")
      FileUtils.cp_r(File.join(ROOT, "experiments/spec_workflow"), app)
      ruby_spec = File.join(app, "test/rules_spec.rb")
      includes(capture(RbConfig.ruby, ruby_spec), "3 runs", "0 failures")
      includes(specs(File.dirname(ruby_spec)), "Score rules\n  #adjusted_score\n    adds the bonus before doubling",
               "3 examples, 0 failures")
      includes(capture(*CLI, "test", ruby_spec), "Score rules\n  #adjusted_score", "3 examples, 0 failures")
      includes(capture(*CLI, "test", "--format", "native", ruby_spec), "3 passed")
      includes(specs(ruby_spec, "--name", "zero score"), "includes the bonus for a zero score", "1 example, 0 failures")
      includes(specs(ruby_spec, "--name", "no such example", success: false), "no examples matched")
      File.write(ruby_spec, File.read(ruby_spec).sub("must_equal 6", "must_equal 99"))
      includes(capture(RbConfig.ruby, ruby_spec, success: false), "1 failures")
      includes(specs(ruby_spec, success: false), "zero score (FAILED)", "#{ruby_spec}:11", "3 examples, 1 failure")

      duplicate = File.join(app, "duplicate_spec.rb")
      File.write(duplicate, <<~RUBY)
        require "minitest/autorun"
        describe "same group" do
          it "same example" do
            assert_equal 1, 1
          end
          it "same example" do
            assert_equal 2, 3
          end
        end
      RUBY
      output = specs(duplicate, success: false)
      includes(output, "same example\n", "same example (FAILED)", "2 examples, 1 failure", "#{duplicate}:7")
      File.write(duplicate, "require 'minitest/autorun'\ndescribe 'hooks' do\n  before { puts 'setup' }\nend\n")
      includes(specs(duplicate, success: false), "#{duplicate}:3", "hooks, let, and subject are not supported")

      order = File.join(app, "order_spec.rb")
      File.write(order, <<~RUBY)
        require "minitest/autorun"
        def actual
          puts "actual_called"
          1
        end
        def expected
          puts "expected_called"
          2
        end
        describe "evaluation order" do
          it "evaluates actual before expected" do
            _(actual).must_equal expected
          end
        end
      RUBY
      includes(specs(order, success: false), "actual_called\nexpected_called", "1 example, 1 failure")

      binding = File.join(app, "binding.rb")
      native = File.join(app, "native/score_spec.rb")
      includes(specs(native, "--plugin", binding), "Hand-written Rust score rules", "2 examples, 0 failures")
      rust = File.join(app, "rust/score_rules/src/lib.rs")
      File.write(rust, File.read(rust).sub("checked_mul(2)", "checked_mul(3)"))
      includes(specs(native, "--plugin", binding, success: false), "adds the bonus before doubling (FAILED)",
               "2 examples, 2 failures", "#{native}:7")
      File.write(native, File.read(native).sub("adjusted_score(12)", 'adjusted_score("wrong")'))
      includes(specs(native, "--plugin", binding, success: false), "#{native}:7", "expects int")

      class_test = File.join(ROOT, "experiments/debug_workflow/test/rules_test.rb")
      includes(specs(class_test), "RulesTest", "test_adjusted_score", "2 examples, 0 failures")
    end
    puts "Minitest::Spec: CRuby/native parity, documentation output, filtering, failures, duplicate descriptions, and evaluation order passed."
    puts "Hand-written Rust crate: specs passed, then caught a deliberate implementation change."
  end
end

SpecWorkflowChecks.verify
