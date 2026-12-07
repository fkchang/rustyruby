require "minitest/autorun"

module Greeting
  def greet(name)
    "Hello #{name}"
  end
end

class Host
  include Greeting
end

class CustomHost
  include Greeting

  def greet(name)
    "Welcome #{name}"
  end
end

class ModulesTest < Minitest::Test
  def test_mixed_in_behavior
    assert_equal "Hello Ada", Host.new.greet("Ada")
  end

  def test_a_class_can_override_a_mixed_in_method
    assert_equal "Welcome Ada", CustomHost.new.greet("Ada")
  end
end
