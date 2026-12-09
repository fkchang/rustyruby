require "minitest/autorun"
require "json"
require_relative "../live_discovery"

class LiveDiscoveryTest < Minitest::Test
  def envelope
    {"type" => "discovery", "version" => 1,
     "title" => "12/8/2026 admin, billing engine deploy",
     "systems" => ["admin", "billing-engine"],
     "elsewhere_note" => nil, "unrecognized_note" => "Unknown: typo",
     "spoken_note" => "Elsewhere: labs", "cms_skipped" => false}
  end

  def test_reads_valid_and_empty_candidate_sets
    result = parse_live_discovery([JSON.generate(envelope)])
    assert_equal ["admin", "billing-engine"], result.systems
    assert_equal "", result.elsewhere_note
    assert_equal "Unknown: typo", result.unrecognized_note
    assert_equal "", result.error

    empty = parse_live_discovery([JSON.generate(envelope.merge("systems" => [],
      "title" => "12/8/2026  deploy"))])
    assert_empty empty.systems
    assert_equal "", empty.error
  end

  def test_rejects_schema_and_service_errors
    [[], ["{}", "{}"],
     [JSON.generate(envelope.merge("version" => 2))],
     [JSON.generate(envelope.merge("systems" => ["admin", "admin"]))],
     [JSON.generate(envelope.merge("systems" => ["admin\nother"]))],
     [JSON.generate(envelope.merge("cms_skipped" => "false"))],
     [JSON.generate(envelope.merge("spoken_note" => 9))],
     [JSON.generate(envelope.merge("title" => "raw debug"))]
    ].each do |lines|
      refute_empty parse_live_discovery(lines).error
    end
  end

  def test_invalid_json_is_explicit_parser_failure
    assert_raises(JSON::ParserError) { parse_live_discovery(["{bad json}"]) }
  end
end
