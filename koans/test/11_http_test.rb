require "minitest/autorun"
require "net/http"

class HttpTest < Minitest::Test
  def test_prepare_a_request_without_sending_it
    request = Net::HTTP::Get.new("/jobs")
    request["Accept"] = "application/json"
    assert_equal "application/json", request["accept"]
  end

  def test_overwrite_and_missing_headers
    request = Net::HTTP::Get.new("/search?q=ruby")
    assert_equal "GET", request.method
    assert_equal "/search?q=ruby", request.path
    request["X-Mode"] = "first"
    request["x-mode"] = "last"
    assert_equal "last", request["X-MODE"]
    missing = request["X-Unknown"]
    assert missing.nil?
  end
end
