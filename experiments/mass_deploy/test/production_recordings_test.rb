require "minitest/autorun"
require_relative "../model"
require_relative "../replay"

class ProductionRecordingsTest < Minitest::Test
  RECORDINGS = File.expand_path("../recordings/2026-12-23", __dir__)
  SYSTEMS = %w[admin worker-a worker-b worker-c].freeze

  def test_authentication_failure_preserves_admin_gate
    trace = load_recording("auth-failure")
    assert_equal SYSTEMS, trace.systems
    assert_equal 17, trace.entries.length
    assert_equal 15_335, trace.entries.last.fetch("at_ms")
    assert_equal 1, trace.entries.last.fetch("status")
    assert_equal ["deploying admin"], lines(trace).grep(/^deploying /)
    assert_includes lines(trace), "admin failed - skipping: worker-a, worker-b, worker-c"

    model = apply_lines(trace, "live")
    assert_equal %w[failed pending pending pending], model.statuses
    finished = model.finish_live(1, false, false)
    assert_equal "failed", finished.phase
    assert_equal ["failed", "not started", "not started", "not started"], finished.statuses
    assert_equal "failed", apply_lines(trace, "replay").record_exit(1).phase
  end

  def test_retry_preserves_admin_first_and_overlapping_workers
    trace = load_recording("successful-retry")
    assert_equal SYSTEMS, trace.systems
    assert_equal 69, trace.entries.length
    assert_equal 248_460, trace.entries.last.fetch("at_ms")
    assert_equal 0, trace.entries.last.fetch("status")
    assert_admin_before_parallel_workers(trace)
    %w[live replay].each do |mode|
      model = apply_lines(trace, mode)
      finished = mode == "live" ? model.finish_live(0, false, false) : model.record_exit(0)
      assert_equal "done", finished.phase
      assert_equal Array.new(4, "done"), finished.statuses
      assert_equal %w[147.90 81.49 59.20 76.32], finished.elapsed
    end
  end

  private

  def assert_admin_before_parallel_workers(trace)
    starts = trace.entries.select { |event| event.fetch("text", "").start_with?("deploying ") }
    assert_equal SYSTEMS.map { |name| "deploying #{name}" }, starts.map { |event| event.fetch("text") }
    admin_done, *worker_done = trace.entries.select { |event| event.fetch("text", "").include?(" deployed in ") }
    assert_operator admin_done.fetch("at_ms"), :<, starts[1].fetch("at_ms")
    assert_operator starts.last.fetch("at_ms"), :<, worker_done.first.fetch("at_ms")
    assert_equal 6, starts.last.fetch("at_ms") - starts[1].fetch("at_ms")
  end

  def load_recording(name)
    read_mass_deploy_replay(File.join(RECORDINGS, "#{name}.jsonl"))
  end

  def lines(trace)
    trace.entries.filter_map { |event| event["text"] }
  end

  def apply_lines(trace, mode)
    model = new_mass_deploy_model(trace.systems, mode).confirm(0)
    trace.entries.each do |event|
      if event.fetch("type") == "line"
        model = model.record_line(event.fetch("text"), event.fetch("at_ms"))
      end
    end
    model
  end
end
