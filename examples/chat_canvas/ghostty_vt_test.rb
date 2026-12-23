require 'minitest/autorun'
require_relative 'webkit/fetch_ghostty'

class GhosttyVtTest < Minitest::Test
  def setup
    @dir = Dir.mktmpdir
    @target = File.join(@dir, 'ghostty-vt')
    FileUtils.mkdir_p(@target)
    File.write(File.join(@target, 'libghostty-vt.a'), 'other version')
    @download = File.join(@dir, 'library.zip')
    File.write(@download, 'not the pinned file')
  end

  def teardown = FileUtils.rm_rf(@dir)

  def test_rejects_a_file_with_the_wrong_checksum_and_drops_the_old_library
    _, message = capture_io { refute GhosttyVt.install(url: "file://#{@download}", target: @target) }
    assert_includes message, 'checksum does not match'
    refute_path_exists @target
  end

  def test_a_failed_download_is_reported
    _, message = capture_subprocess_io { refute GhosttyVt.install(url: "file://#{@dir}/missing", target: @target) }
    assert_includes message, 'Could not install libghostty-vt'
    refute_path_exists @target
  end

  def test_the_pinned_version_is_not_downloaded_again
    File.write(File.join(@target, 'installed'), GhosttyVt::SHA256)
    assert_silent { assert GhosttyVt.install(url: 'file:///missing', target: @target) }
    assert_path_exists File.join(@target, 'libghostty-vt.a')
  end
end
