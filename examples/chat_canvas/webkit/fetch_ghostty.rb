# Download the pinned libghostty-vt, which the terminal is built on. The run script
# calls this before each build and stops if it fails.
# To upgrade, change both constants. Each release lists its checksums in SHA256SUMS.
require 'digest'
require 'fileutils'
require 'tmpdir'

module GhosttyVt
  VERSION = '1.1.0'
  SHA256 = 'b5f38b438b152a9814ecb17b97b8303e61a56533613034f4486af4395def236a'
  URL = "https://release.files.ghostty.org/libghostty-vt/#{VERSION}/ghostty-vt-#{VERSION}.xcframework.zip"
  TARGET = File.expand_path('../.build/ghostty-vt', __dir__)

  module_function

  def install(url: URL, sha256: SHA256, target: TARGET)
    stamp = File.join(target, 'installed')
    return true if File.file?(stamp) && File.read(stamp) == sha256

    # Never build against a different version than the pinned one.
    FileUtils.rm_rf(target)
    Dir.mktmpdir('ghostty-vt') do |dir|
      zip = File.join(dir, 'library.zip')
      puts "Downloading libghostty-vt #{VERSION} (16 MB, once)"
      system('curl', '-fsSL', '--connect-timeout', '10', '--max-time', '300', '-o', zip, url, exception: true)
      raise 'checksum does not match' unless Digest::SHA256.file(zip).hexdigest == sha256

      system('unzip', '-q', zip, '-d', dir, exception: true)
      slice = Dir[File.join(dir, '*.xcframework/macos-*')].fetch(0)
      FileUtils.mkdir_p(target)
      system('lipo', File.join(slice, 'libghostty-vt.a'), '-thin', 'arm64', '-output', File.join(target, 'libghostty-vt.a'), exception: true)
      FileUtils.cp_r(File.join(slice, 'Headers'), File.join(target, 'include'))
      File.write(stamp, sha256)
    end
    true
  rescue StandardError => error
    FileUtils.rm_rf(target)
    $stderr.puts "Could not install libghostty-vt #{VERSION}: #{error.message}"
    false
  end
end

exit GhosttyVt.install if $PROGRAM_NAME == __FILE__
