require "minitest/autorun"
require "rbconfig"
require "tmpdir"
require_relative "../lib/ruby2rust/process_stream"

class ProcessStreamTest < Minitest::Test
  FIXTURE = File.expand_path("fixtures/child.rb", __dir__)

  def test_merges_output_and_preserves_final_partial_line_before_exit
    process = command("alternating").start
    events = drain(process)
    assert_equal %w[line line line exit], events.map(&:kind)
    assert_equal ["out-one", "err-two", "last-without-newline"], events.first(3).map(&:text)
    assert_equal 0, events.last.exit_code
    assert_equal "closed", process.poll.kind
  ensure
    process&.close
  end

  def test_wait_reaps_without_discarding_large_buffered_output
    process = command("large").start
    process.wait
    events = drain(process)
    assert_equal 8_000, events.count { |event| event.kind == "line" }
    assert_equal "exit", events.last.kind
    assert_equal 0, events.last.exit_code
  ensure
    process&.close
  end

  def test_spawn_failure_is_one_terminal_error
    process = ProcessStream.command("/path/that/does/not/exist").start
    event = process.poll
    assert_equal "spawn_error", event.kind
    assert_equal(-1, event.exit_code)
    refute_empty event.text
    assert_equal "closed", process.poll.kind
    process.cancel
    process.close
  end

  def test_executable_metacharacters_do_not_invoke_a_shell
    Dir.mktmpdir do |dir|
      marker = File.join(dir, "injected")
      process = ProcessStream.command("missing; touch #{marker}").start
      assert_equal "spawn_error", process.poll.kind
      refute File.exist?(marker)
      process.close
    end
  end

  def test_signal_is_distinct_from_success
    process = command("signal").start
    event = drain(process).last
    assert_equal "signal", event.kind
    assert_operator event.signal_number, :>, 0
    assert_equal(-1, event.exit_code)
    refute_equal "exit", event.kind
  ensure
    process&.close
  end

  def test_cwd_argv_env_and_null_stdin
    Dir.mktmpdir do |dir|
      process = command("inspect").arg("value with spaces").cwd(dir)
        .env("PROCESS_STREAM_TOKEN", "present").unset_env("BUNDLE_GEMFILE").start
      lines = drain(process).select { |event| event.kind == "line" }.map(&:text)
      assert_equal ["cwd=#{File.realpath(dir)}", "arg=value with spaces", "token=present", "bundle=false", "stdin=true"], lines
      process.close
    end
  end

  def test_cancel_kills_process_group_and_reaps
    Dir.mktmpdir do |dir|
      pid_path = File.join(dir, "grandchild.pid")
      process = command("tree").arg(pid_path).start
      wait_for_file(pid_path)
      grandchild = Integer(File.read(pid_path))
      process.cancel
      events = drain(process)
      refute events.any? { |event| event.kind == "cleanup_error" }
      terminal = events.last
      assert_equal "signal", terminal.kind
      wait_for_gone(grandchild)
      process.cancel
      process.close
      assert_equal "closed", process.poll.kind
    end
  end

  def test_denied_group_signals_return_cleanup_error_without_blocking
    process = command("idle").start
    pid = process.instance_variable_get(:@pid)
    process.define_singleton_method(:signal_group) { |_signal| Errno::EPERM.new("injected denial") }
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    process.cancel
    assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :<, 2
    assert_equal "cleanup_error", process.poll.kind
  ensure
    process&.close
    if pid
      Process.kill("KILL", pid) rescue nil
      Process.waitpid(pid) rescue nil
    end
  end

  private

  def command(mode)
    ProcessStream.command(RbConfig.ruby).arg(FIXTURE).arg(mode)
  end

  def drain(process)
    events = []
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 8
    loop do
      event = process.poll
      events << event unless event.kind == "pending"
      return events if %w[exit signal spawn_error].include?(event.kind)
      raise "process stream timed out" if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
      sleep 0.005 if event.kind == "pending"
    end
  end

  def wait_for_file(path)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 3
    until File.exist?(path)
      raise "fixture child did not start" if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
      sleep 0.005
    end
  end

  def wait_for_gone(pid)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 3
    loop do
      Process.kill(0, pid)
      raise "fake grandchild survived group cancellation" if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
      sleep 0.01
    rescue Errno::ESRCH
      return
    end
  end
end
