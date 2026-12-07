require "minitest/autorun"
require "json"

class JsonTest < Minitest::Test
  def test_extract_a_number
    data = JSON.parse('{"count":7}')
    assert_equal 7, data.fetch("count")
  end

  def test_nested_data_keeps_its_types
    data = JSON.parse('{"jobs":[{"name":"admin","ready":false,"error":null}]}')
    job = data.fetch("jobs").fetch(0)
    assert_equal "admin", job.fetch("name")
    assert job.fetch("error").nil?
    assert_equal false, job.fetch("ready")
    refute job.fetch("ready") == "false"
  end
end
