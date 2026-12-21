require "minitest/autorun"
require_relative "check"

class ContractTest < Minitest::Test
  def setup
    @source = File.join(__dir__, "discount.rb")
    @policy = File.join(__dir__, "policy.rb")
    @contract = Contract.new(@source, @policy)
  end

  def test_domain
    assert_nil @contract.rejection([0, 0])
    assert_nil @contract.rejection([1_000_000, 100])
    assert_equal "supported price in cents", @contract.rejection([-1, 50]).description
    assert_equal "valid percentage", @contract.rejection([1, 101]).description
    assert_raises(ArgumentError) { @contract.rejection([1.0, 50]) }
    assert_raises(ArgumentError) { Check.new(@source).run([[1, -1]]) }
  end

  def test_bindings_are_checked_even_when_arity_matches
    Dir.mktmpdir do |dir|
      path = File.join(dir, "swapped.rb")
      File.write(path, File.read(@policy).sub("cents, percent, result", "percent, cents, result"))
      error = assert_raises(ArgumentError) { Contract.new(@source, path) }
      assert_includes error.message, "swapped.rb:5 expected |cents, percent, result|"
    end
  end

  def test_policy_against_hand_calculated_examples
    [[1, 49, 0], [1, 50, 1], [1, 51, 1], [3, 50, 2], [999_999, 100, 999_999]].each do |cents, rate, saved|
      assert_empty @contract.violations([cents, rate], saved)
    end
    assert_equal ["nearest cent, half up"], @contract.violations([1, 50], 0).map(&:description)
    refute_empty @contract.violations([1, 49], 1)
  end

  def test_mismatch_with_a_single_bad_runtime
    output, = capture_io { refute Check.new(@source).compare([[1, 50]], [1], [0]) }
    assert_includes output, "parity mismatches=1"
    assert_includes output, "CRuby contract failures=0"
    assert_includes output, "RustyRuby contract failures=1"
  end

  def test_generated_cases_on_both_runtimes
    output, = capture_io { assert Check.new(@source).run }
    assert_includes output, "checked inputs=156  excluded=34"
    assert_includes output, "parity mismatches=0"
  end

  def test_agreement_on_truncation_is_a_contract_failure
    mutant = File.join(__dir__, "truncating.rb")
    output, = capture_io { refute Check.new(mutant).run }
    assert_includes output, "parity mismatches=0"
    assert_includes output, "truncating.rb:1 discount(cents=1, percent=50) result=0"
    assert_includes output, "policy.rb:6 ensures nearest cent, half up"
    assert_includes output, "CRuby contract failures=61"
    assert_includes output, "RustyRuby contract failures=61"
  end
end
