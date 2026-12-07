require "minitest/autorun"

def required_port(settings)
  settings.fetch("port")
rescue KeyError
  8080
end

class RescueTest < Minitest::Test
  def test_recover_from_a_missing_key
    assert_equal 8080, required_port({"timeout" => 5})
  end

  def test_an_existing_key_skips_the_handler
    assert_equal 3000, required_port({"port" => 3000})
  end
end
