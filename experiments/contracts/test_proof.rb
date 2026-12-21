require "minitest/autorun"
require_relative "proof"
require_relative "check"

class ProofTest < Minitest::Test
  def with_policy(text)
    Dir.mktmpdir do |dir|
      policy = File.join(dir, "policy.rb")
      File.write(policy, text)
      yield Proof.new("discount.rb", policy)
    end
  end

  def test_changes_to_both_kinds_of_clause_reach_rust
    policy = File.read("policy.rb").sub("1_000_000", "750").sub("> -50", ">= -49")
    with_policy(policy) do |proof|
      assert_includes proof.harness, "p_cents <= 750_i128"
      assert_includes proof.harness, "p_error >= -49_i128"
    end
  end

  def test_unsupported_predicate_is_rejected
    with_policy(File.read("policy.rb").sub("error > -50", "error.positive?")) do |proof|
      error = assert_raises(ArgumentError) { proof.harness }
      assert_includes error.message, "policy.rb:8 unsupported contract syntax"
    end
  end

  def verify(source, expected_exit)
    Dir.mktmpdir do |dir|
      file = File.join(dir, "example.rs")
      File.write(file, Proof.new(source).generate)
      log, status = Open3.capture2e("kani", file, "--solver", "kissat",
                                    "-Z", "concrete-playback", "--concrete-playback", "print", chdir: dir)
      assert_equal expected_exit, status.exitstatus, log
      assert_includes log, "1 of 1 cover properties satisfied"
      assert_match(/Status: SUCCESS\s+- Description: .*policy.rb:5/, log)
      log
    end
  end

  def test_correct
    log = verify("discount.rb", 0)
    assert_match(/Status: SUCCESS\s+- Description: .*policy.rb:6/, log)
  end

  def test_counterexample
    log = verify("truncating.rb", 1)
    assert_match(/Failed Checks: .*policy.rb:6 nearest cent, half up/, log)
    # Decode the assertion's two little-endian i64s, excluding coverage examples.
    playback = log[/Check for `assertion`:[^\n]*policy.rb:6.*?concrete_playback_run/m]
    refute_nil playback
    args = playback.scan(/vec!\[([0-9, ]+)\]/).map do |bytes|
      bytes.first.split(",").map { |n| Integer(n) }.pack("C*").unpack1("q<")
    end
    assert_equal 2, args.size
    refute Check.new("truncating.rb").run([args])
    assert Check.new("discount.rb").run([args])
  end
end
