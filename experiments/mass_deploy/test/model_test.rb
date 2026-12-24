require "minitest/autorun"
require "json"
require "tempfile"
require_relative "../model"
require_relative "../replay"

class MassDeployModelTest < Minitest::Test
  def test_admin_finishes_before_rest_starts_once
    model = new_mass_deploy_model(["admin", "billing-engine", "orders"], "test").confirm(100)
    assert_equal ["deploying", "pending", "pending"], model.statuses
    assert_equal [100, -1, -1], model.started

    before = model.tick(2099)
    assert_equal ["deploying", "pending", "pending"], before.statuses

    at = before.tick(2100)
    assert_equal ["done", "deploying", "deploying"], at.statuses
    assert_equal [100, 2100, 2100], at.started
    assert_equal "2.00", at.elapsed.first

    again = at.tick(2101)
    assert_equal [100, 2100, 2100], again.started
    assert_equal "2.00", again.elapsed.first
    assert_equal "deploying", again.phase

    assert_equal "done", again.tick(6100).phase
  end

  def test_empty_and_no_admin_selection
    assert_equal "nothing_to_deploy", new_mass_deploy_model([], "test").phase
    model = new_mass_deploy_model(["billing-engine", "orders"], "test").confirm(80)
    assert_equal [80, 80], model.started
    assert_equal ["deploying", "deploying"], model.statuses
  end

  def test_cancel_starts_nothing
    model = new_mass_deploy_model(["admin"], "test").cancel
    assert_equal "cancelled", model.phase
    assert_equal ["pending"], model.statuses
  end

  def test_markers_only_change_selected_services_and_require_numeric_duration
    model = new_mass_deploy_model(["admin"], "replay").confirm(0)
    model = model.record_line("deploying unknown", 1)
    model = model.record_line("unknown deployed in 2.0 seconds", 2)
    model = model.record_line("admin deployed in garbage seconds", 3)
    model = model.record_line("admin deployed in 1oops seconds", 4)
    model = model.record_line("admin deployed in  -1 seconds", 5)
    model = model.record_line("admin deployed in 1. 5 seconds", 6)
    assert_equal ["pending"], model.statuses
    assert_equal 6, model.log.length

    model = model.record_line("deploying admin", 10)
    model = model.record_line("admin deployed in 2.375 seconds", 20)
    assert_equal ["done"], model.statuses
    assert_equal ["2.38"], model.elapsed
    assert_equal "done", model.record_exit(0).phase
  end

  def test_failed_marker_and_exit_never_announce_success
    model = new_mass_deploy_model(["admin", "billing-engine"], "replay").confirm(0)
    model = model.record_line("deploying admin", 0)
    model = model.record_line("admin FAILED: bad", 2)
    model = model.record_line("admin deployed in 3 seconds", 3)
    assert_equal ["failed", "pending"], model.statuses
    assert_equal "failed", model.record_exit(0).phase
    assert_equal ["failed", "failed"], model.record_exit(1).statuses
  end

  def test_tail_keeps_newest_lines
    model = new_mass_deploy_model(["admin"], "replay")
    15.times { |index| model = model.record_line("line #{index}", index) }
    assert_equal (3..14).map { |index| "line #{index}" }, model.tail(12)
    assert_equal (12..14).map { |index| "line #{index}" }, model.tail(3)
  end

  def test_live_admin_failure_keeps_unstarted_service_distinct
    model = new_mass_deploy_model(["admin", "billing-engine"], "live").confirm(0)
    model = model.record_line("deploying admin", 0)
    model = model.record_line("admin FAILED: rejected", 10)
    finished = model.finish_live(1, false, false)
    assert_equal "failed", finished.phase
    assert_equal ["failed", "not started"], finished.statuses
  end

  def test_live_interruption_does_not_fabricate_completions
    model = new_mass_deploy_model(["admin", "billing-engine"], "live").confirm(0)
    model = model.record_line("deploying admin", 0)
    finished = model.finish_live(-1, true, false)
    assert_equal "interrupted", finished.phase
    assert_equal ["unknown", "not started"], finished.statuses
  end

  def test_live_transport_error_and_late_failure_marker_override_exit_zero
    model = new_mass_deploy_model(["admin"], "live").confirm(0)
    model = model.record_line("deploying admin", 0)
    model = model.record_line("admin deployed in 1.00 seconds", 1000)
    assert_equal "done", model.finish_live(0, false, false).phase
    assert_equal "failed", model.finish_live(0, false, true).phase

    model = model.record_line("admin FAILED: late", 1001)
    assert_equal ["failed"], model.statuses
    assert_equal "failed", model.finish_live(0, false, false).phase
    assert_equal "failed", model.finish_live(1, false, false).phase
  end

  def test_live_log_retains_newest_twelve_without_growing_with_output
    model = new_mass_deploy_model(["admin"], "live").confirm(0)
    100.times { |index| model = model.record_line("output #{index}", index) }
    assert_equal 12, model.log.length
    assert_equal "output 88", model.log.first
    assert_equal "output 99", model.log.last
  end
end

class MassDeployReplayTest < Minitest::Test
  def test_actual_recording_and_equal_time_order
    actual = read_mass_deploy_replay(File.expand_path("../admin-replay.jsonl", __dir__))
    assert_equal ["admin"], actual.systems
    assert_equal 23, actual.entries.length
    assert_equal 5000, actual.entries[-2].fetch("at_ms")
    refute mass_deploy_event_due?(actual.entries[2], 249)
    assert mass_deploy_event_due?(actual.entries[2], 250)
    assert mass_deploy_event_due?(actual.entries[2], 251)

    replay = load_lines([
      {type: "header", version: 1, systems: ["admin", "billing-engine"]},
      {type: "line", at_ms: 0, text: "deploying admin"},
      {type: "line", at_ms: 10, text: "deploying billing-engine"},
      {type: "line", at_ms: 10, text: "admin deployed in 0.01 seconds"},
      {type: "line", at_ms: 10, text: "billing-engine deployed in 0.01 seconds"},
      {type: "exit", at_ms: 11, status: 0}
    ])
    assert_equal ["deploying billing-engine", "admin deployed in 0.01 seconds"],
      replay.entries[2..3].map { |entry| entry.fetch("text") }
    refute mass_deploy_event_due?(replay.entries[2], 9)
    assert mass_deploy_event_due?(replay.entries[2], 10)
    assert mass_deploy_event_due?(replay.entries[3], 10)
  end

  def test_rejects_malformed_recordings
    header = {type: "header", version: 1, systems: ["admin"]}
    line = {type: "line", at_ms: 0, text: "deploying admin"}
    exit_event = {type: "exit", at_ms: 1, status: 0}
    invalid = [
      [],
      [{type: "header", version: 2, systems: ["admin"]}, exit_event],
      [{type: "header", version: 1, systems: []}, exit_event],
      [{type: "header", version: 1, systems: ["admin", "admin"]}, exit_event],
      [{type: "header", version: 1, systems: [""]}, exit_event],
      [{type: "header", version: 1, systems: ["a\nb"]}, exit_event],
      [header, {type: "line", at_ms: -1, text: "x"}, exit_event],
      [header, {type: "line", at_ms: 2, text: "x"}, exit_event],
      [header, {type: "line", at_ms: 0.5, text: "x"}, exit_event],
      [header, {type: "line", at_ms: 0, text: 2}, exit_event],
      [header, {type: "other", at_ms: 0}, exit_event],
      [header, {type: "exit", at_ms: 0, status: -1}],
      [header, {type: "exit", at_ms: 0, status: 256}],
      [header, {type: "exit", at_ms: 0, status: "0"}],
      [header, exit_event, line],
      [header, line]
    ]
    invalid.each do |records|
      _out, _err = capture_io { assert_raises(SystemExit) { load_lines(records) } }
    end
    Tempfile.create(["invalid", ".jsonl"]) do |file|
      file.write("{bad json}\n")
      file.flush
      assert_raises(JSON::ParserError) { read_mass_deploy_replay(file.path) }
    end
  end

  private

  def load_lines(records)
    Tempfile.create(["recording", ".jsonl"]) do |file|
      records.each { |record| file.puts(JSON.generate(record)) }
      file.flush
      read_mass_deploy_replay(file.path)
    end
  end
end
