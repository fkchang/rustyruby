require "minitest/autorun"
require "tmpdir"
require "fileutils"
require_relative "../native_setup"

class RealNativeShellTest < Minitest::Test
  ROOT = File.expand_path("..", __dir__)

  def test_pinned_cli_creates_native_only_and_installs_storage_adapters
    Dir.mktmpdir do |dir|
      FileUtils.cp("#{ROOT}/templates/realnative.toml", "#{dir}/realnative.toml")
      RustyRubyRealNative::NativeSetup.run(dir)
      assert File.file?("#{dir}/realnative.toml")
      assert File.file?("#{dir}/native/android/gradlew")
      android = File.read("#{dir}/native/android/app/src/main/kotlin/dev/realnative/examples/rustyruby/MainActivity.kt")
      ios = File.read("#{dir}/native/ios/RustyRubyPrototype/App.swift")
      assert_includes android, "AndroidAppPaths(this)"
      assert_includes android, "KeystoreSecureStorage(this)"
      assert_includes ios, "FileManagerAppPaths()"
      assert_includes ios, "KeychainSecureStorage()"
      assert_equal File.read("#{ROOT}/templates/realnative.toml"), File.read("#{dir}/realnative.toml")
    end
  end

  def test_existing_native_directory_is_preserved
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p("#{dir}/native")
      File.write("#{dir}/native/user.txt", "keep")
      assert_raises(RuntimeError) { RustyRubyRealNative::NativeSetup.run(dir) }
      assert_equal "keep", File.read("#{dir}/native/user.txt")
    end
  end
end
