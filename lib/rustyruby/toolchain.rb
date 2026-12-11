require "fileutils"
require "json"
require "open3"
require "pathname"
require "rbconfig"

module RustyRuby
  class Toolchain
    class Error < StandardError; end

    MINIMUM_RUST = "1.92.0"
    INSTALL_RUST = "1.98.1"
    attr_reader :environment, :versions, :problems, :rustc, :cargo

    def initialize
      @ready = false
    end

    def cargo_home
      File.expand_path(ENV.fetch("CARGO_HOME", File.join(Dir.home, ".cargo")))
    end

    def preference_file
      File.join(ENV.fetch("XDG_CONFIG_HOME", File.join(Dir.home, ".config")), "rustyruby", "toolchain.json")
    end

    def explicit_selection
      return "RUSTUP_TOOLCHAIN=#{ENV['RUSTUP_TOOLCHAIN']}" if ENV.key?("RUSTUP_TOOLCHAIN")
      Pathname.pwd.ascend do |directory|
        %w[rust-toolchain.toml rust-toolchain].each do |name|
          path = directory.join(name)
          return path.to_s if path.file?
        end
      end
      nil
    end

    def refresh
      @environment = {"RUSTUP_AUTO_INSTALL" => "0"}
      preferred = nil
      preferences = preference_file
      unless File.file?(preferences)
        preferences = File.join(ENV.fetch("XDG_CONFIG_HOME", File.join(Dir.home, ".config")), "ruby2rust", "toolchain.json")
      end
      if !explicit_selection && File.file?(preferences)
        preferred = JSON.parse(File.read(preferences)).fetch("toolchain")
        raise Error, "invalid rustyruby toolchain preference: #{preferences}" unless preferred.is_a?(String) && preferred.match?(/\A\d+\.\d+\.\d+\z/)
        @environment["RUSTUP_TOOLCHAIN"] = preferred
      end
      paths = ENV.fetch("PATH", "").split(File::PATH_SEPARATOR)
      bin = File.join(cargo_home, "bin")
      paths = preferred || explicit_selection ? [bin, *paths] : [*paths, bin]
      @environment["PATH"] = paths.uniq.join(File::PATH_SEPARATOR)
      @versions = {}
      @problems = []
      @rustc = find("rustc")
      @cargo = find("cargo")
      check_version("rustc", @rustc)
      check_version("cargo", @cargo)
      @ready = @problems.empty?
    rescue JSON::ParserError, KeyError => error
      raise Error, "cannot read #{preferences}: #{error.message}"
    end

    def ready?
      @ready
    end

    def ensure!
      return self if @ready || refresh
      Setup.new(self).run(repl: false)
      self
    end

    def find(name)
      names = Gem.win_platform? ? ["#{name}.exe", name] : [name]
      @environment.fetch("PATH").split(File::PATH_SEPARATOR).each do |directory|
        names.each do |filename|
          path = File.expand_path(filename, directory)
          return path if File.file?(path) && File.executable?(path)
        end
      end
      nil
    end

    def remember(version)
      FileUtils.mkdir_p(File.dirname(preference_file))
      File.write(preference_file, JSON.pretty_generate({toolchain: version}) + "\n")
    end

    private

    def check_version(name, path)
      unless path
        @problems << "#{name} is not installed or could not be found"
        return
      end
      out, err, status = Open3.capture3(@environment, [path, path], "--version")
      unless status.success?
        @problems << "#{name} is unavailable: #{(err.empty? ? out : err).strip}"
        return
      end
      @versions[name] = out.strip
      version = out[/\A#{name} (\d+\.\d+\.\d+)/, 1]
      unless version
        @problems << "unrecognized #{name} version output: #{out.strip}"
        return
      end
      if name == "rustc" && Gem::Version.new(version) < Gem::Version.new(MINIMUM_RUST)
        @problems << "rustyruby requires Rust #{MINIMUM_RUST}+; found #{out.strip}"
      end
    end
  end
end
