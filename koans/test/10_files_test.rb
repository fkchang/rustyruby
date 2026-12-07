require "minitest/autorun"

class FilesTest < Minitest::Test
  def test_read_the_first_line
    assert_equal "ready", File.read(File.join(__dir__, "status.txt")).chomp
  end

  def test_the_filename_can_be_chosen_at_runtime
    filename = "status.txt"
    path = File.join(__dir__, filename)
    assert_equal "ready\n", File.read(path)
  end
end
