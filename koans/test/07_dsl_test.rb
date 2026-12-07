require "minitest/autorun"
require "phlex"

class Notice < Phlex::HTML
  def emphasis
    strong { yield }
  end

  def view_template
    emphasis { plain "Ada & Bo" }
  end
end

class DslTest < Minitest::Test
  def test_a_ruby_method_can_wrap_nested_content
    assert_equal "<strong>Ada &amp; Bo</strong>", Notice.new.call
  end
end
