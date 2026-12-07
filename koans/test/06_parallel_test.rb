require "minitest/autorun"
require "parallel"

class ParallelTest < Minitest::Test
  def test_workers_read_shared_input_and_return_results_in_input_order
    names = ["Zoe", "Ada", "Bo"]
    prefix = "Hello"
    greetings = Parallel.map(names, in_threads: 2) { |name| "#{prefix} #{name}" }
    assert_equal ["Hello Zoe", "Hello Ada", "Hello Bo"], greetings
    assert_equal 3, names.length
  end
end
