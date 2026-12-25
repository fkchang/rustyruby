require "fileutils"
require "open3"
require "tmpdir"
require_relative "generator"

module RustyRubyRealNative
  module NativeSetup
    def self.run(app)
      upstream = RustyRubyRealNative.upstream
      validate_app(app)
      Dir.mktmpdir("rustyruby-realnative-shell-") do |temporary|
        shell = File.join(temporary, "RustyRubyPrototype")
        scaffold(shell, upstream)
        install_adapters(shell)
        validate_app(app)
        FileUtils.cp_r(File.join(shell, "native"), File.join(app, "native"))
      end
    end

    def self.validate_app(app)
      raise "native/ already exists; refusing to overwrite" if File.exist?(File.join(app, "native"))
      config = File.join(app, "realnative.toml")
      raise "expected generated RustyRubyPrototype config" unless File.file?(config) &&
        File.read(config).include?('name = "RustyRubyPrototype"')
    end

    def self.scaffold(shell, upstream)
      cli = File.join(upstream, "target/debug/realnative")
      raise "build the pinned realnative CLI first" unless File.executable?(cli)
      stdout, stderr, result = Open3.capture3(cli, "new", shell,
        "--name", "RustyRubyPrototype",
        "--bundle-id", "dev.realnative.examples.rustyruby",
        "--framework", upstream)
      raise "realnative new failed: #{stdout}#{stderr}" unless result.success?
    end

    def self.install_adapters(shell)
      android = File.join(shell, "native/android/app/src/main/kotlin/dev/realnative/examples/rustyruby/MainActivity.kt")
      ios = File.join(shell, "native/ios/RustyRubyPrototype/App.swift")
      replace_once(android, "import dev.realnative.examples.rustyruby.ui.Platform\n",
        "import dev.realnative.examples.rustyruby.ui.Platform\n" \
        "import dev.realnative.nm.storage.AndroidAppPaths\n" \
        "import dev.realnative.nm.storage.KeystoreSecureStorage\n")
      replace_once(android, "RealNative.install(Platform())",
        "RealNative.install(Platform(appPaths = AndroidAppPaths(this), secureStorage = KeystoreSecureStorage(this)))")
      replace_once(ios, "RealNative.install(Platform())",
        "RealNative.install(Platform(appPaths: FileManagerAppPaths(), secureStorage: KeychainSecureStorage()))")
    end

    def self.replace_once(path, original, replacement)
      text = File.read(path)
      raise "unexpected scaffold: #{path}" unless text.scan(original).length == 1
      File.write(path, text.sub(original, replacement))
    end
    private_class_method :validate_app, :scaffold, :install_adapters, :replace_once
  end
end

RustyRubyRealNative::NativeSetup.run(ARGV.fetch(0)) if $PROGRAM_NAME == __FILE__
