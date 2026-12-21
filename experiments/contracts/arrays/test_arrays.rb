require "minitest/autorun"
require_relative "generate"

class ArraysTest < Minitest::Test
  def test_snapshot_preserves_identity_and_is_detached
    left = [3]
    shared = StateContract::Snapshot.capture(left, left)
    distinct = StateContract::Snapshot.capture(left, left.dup)
    left[0] = 4
    assert shared.shared?
    refute distinct.shared?
    assert_equal [3], shared.right
    assert_raises(FrozenError) { shared.left << 8 }
  end

  def test_policy_is_translated_and_unsupported_expressions_fail
    Dir.mktmpdir do |dir|
      path = File.join(dir, "policy.rb")
      policy = File.read("policy.rb")
      File.write(path, policy.sub("result == after.right.first", "result == before.right.first"))
      assert_includes ArrayProof.new("replace.rb", path).generate, "assert!(result == before_right.1"
      File.write(path, policy.sub("after.right.first", "after.right.last"))
      assert_raises(ArgumentError) { ArrayProof.new("replace.rb", path).generate }
    end
  end

  def test_correct
    verify("replace.rb", 0)
    replay("replace.rb", 1, 7)
  end

  def test_stale_read
    log = verify("stale.rb", 1)
    assert_match(/Failed Checks: .*policy.rb:10 report the current value/, log)
    playback = log[/Check for `assertion`:[^\n]*policy.rb:10.*?concrete_playback_run/m]
    refute_nil playback
    inputs = playback.scan(/vec!\[([0-9, ]+)\]/).map do |bytes|
      bytes.first.split(",").map { |n| Integer(n) }.pack("C*").unpack1("q<")
    end
    assert_equal 2, inputs.size
    refute_equal(*inputs)
    replay("stale.rb", *inputs)
  end

  private

  def verify(source, expected)
    Dir.mktmpdir do |dir|
      file = File.join(dir, "arrays.rs")
      File.write(file, ArrayProof.new(source).generate)
      log, status = Open3.capture2e("kani", file, "-Z", "concrete-playback",
                                    "--concrete-playback", "print", chdir: dir)
      assert_equal expected, status.exitstatus, log.lines.last(30).join
      assert_harness(log, "distinct", 0)
      assert_harness(log, "shared", expected)
      log
    end
  end

  def assert_harness(log, shape, failures)
    section = log.split("Checking harness verify_#{shape}...").fetch(1).split("SUMMARY:").first
    [2, 6, 10].each do |line|
      outcome = failures == 1 && line == 10 ? "FAILURE" : "SUCCESS"
      assert_match(/Status: #{outcome}\s+- Description: .*policy.rb:#{line} /, section, "#{shape} line #{line}")
    end
    assert_equal failures, section.scan("Status: FAILURE").size
  end

  def replay(source, seed, value)
    contract = StateContract.new(source, "policy.rb")
    expected = [true, false].flat_map do |shared|
      left = [seed]
      right = shared ? left : left.dup
      after, result, failures = contract.observe(left, right, value)
      stale = shared && source == "stale.rb"
      assert_equal(stale ? ["report the current value"] : [], failures.map(&:description))
      puts "#{source} shared=#{shared} seed=#{seed} value=#{value} after=#{after.left},#{after.right} result=#{result}"
      [after.left.length, after.left.first, after.right.length, after.right.first, result]
    end
    calls = "puts shared(#{seed}, #{value}), distinct(#{seed}, #{seed}, #{value})"
    actual = ArrayProof.new(source).execute(calls, "run")
    assert_equal expected, actual.lines.map { |line| Integer(line) }
  end
end
