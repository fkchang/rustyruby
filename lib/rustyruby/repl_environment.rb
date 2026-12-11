require "open3"
require "rbconfig"
require_relative "toolchain"

module RustyRuby
  class ReplEnvironment
    class ExplicitSelectionError < ArgumentError; end
    MINIMUM_RUST = Gem::Version.new("1.98.0")
    TESTED_RUST = "1.98.1"
    BACKEND_VERSION = "0.23.0"
    Selection = Struct.new(:executable, :environment, :rust_version, :engine_version, :rustc, :cargo, :sysroot, keyword_init: true)

    def initialize(toolchain, checkout: File.expand_path("../..", __dir__))
      @tools, @checkout = toolchain, checkout
    end

    def resolve(executable: nil)
      resolve_backend(rust_selection, executable: executable)
    end

    def rust_selection(require_sources: true)
      @tools.refresh
      select_rust(require_sources: require_sources)
    end

    def backend_override
      ENV["RUSTYRB_EVCXR"] || ENV["RUSTYRUBY_EVCXR"] || ENV["RUBY2RUST_EVCXR"]
    end

    def install_root
      File.join(@tools.cargo_home, "rustyruby", "evcxr-#{BACKEND_VERSION}")
    end

    def resolve_backend(selected, executable: nil)
      requested = executable || backend_override
      candidates = requested ? [File.expand_path(requested)] : [@tools.find("evcxr"), File.join(install_root, "bin/evcxr"), *checkout_engines].compact.uniq
      candidates.each do |candidate|
        next unless File.file?(candidate) && File.executable?(candidate)
        begin
          out, err, status = Open3.capture3(selected.environment, candidate, "--version")
        rescue SystemCallError => error
          raise ArgumentError, "Cannot run Evcxr at #{candidate}: #{error.message}" if requested
          next
        end
        version = out[/\b0\.23\.\d+\b/]
        if status.success? && version
          selected.executable, selected.engine_version = candidate, version
          return selected
        end
        raise ArgumentError, "Evcxr 0.23.x is required; #{candidate} reported #{out.strip} #{err.strip}" if requested
      end
      if requested
        raise ArgumentError, "Evcxr executable not found or not executable: #{File.expand_path(requested)}"
      end
      raise ArgumentError, "Evcxr 0.23.x was not found. Run rustyrb setup to install the REPL tools, or use rustyrb repl --evcxr PATH."
    end

    def self.host_target(cpu = RbConfig::CONFIG["host_cpu"], os = RbConfig::CONFIG["host_os"])
      arch = {"arm64" => "aarch64", "aarch64" => "aarch64", "x86_64" => "x86_64"}[cpu]
      platform = os.include?("darwin") ? "apple-darwin" : (os.include?("linux") ? "unknown-linux-gnu" : nil)
      "#{arch}-#{platform}" if arch && platform
    end

    private

    def select_rust(require_sources:)
      environment = @tools.environment.dup
      rustc, cargo = @tools.rustc, @tools.cargo
      rustup = @tools.find("rustup")
      explicit = @tools.explicit_selection
      if rustup && !explicit
        active, _, status = Open3.capture3(environment.merge("RUSTUP_TOOLCHAIN" => nil), rustup, "show", "active-toolchain")
        if status.success? && active.match?(/override|overridden/)
          explicit = active.strip
          name = active.split.first
          environment["RUSTUP_TOOLCHAIN"] = name
          rustc = rustup_binary(environment, rustup, name, "rustc")
          cargo = rustup_binary(environment, rustup, name, "cargo")
          environment["PATH"] = [File.dirname(rustc), environment.fetch("PATH")].join(File::PATH_SEPARATOR) if rustc
        end
      end
      current = probe(environment, rustc, cargo, require_sources: require_sources)
      return current if current
      if explicit
        raise ExplicitSelectionError, "Selected Rust toolchain (#{explicit}) needs Rust 1.98+ and rust-src for the REPL. Keep that selection and install its missing components, or choose a compatible toolchain explicitly."
      end
      if rustup
        out, _, status = Open3.capture3(environment, rustup, "toolchain", "list")
        installed = status.success? ? out.lines.map { |line| line.split.first }.compact : []
        installed.sort_by! { |name| name.start_with?("#{TESTED_RUST}-") || name == TESTED_RUST ? 0 : 1 }
        installed.each do |name|
          rustc = rustup_binary(environment, rustup, name, "rustc")
          cargo = rustup_binary(environment, rustup, name, "cargo")
          next unless rustc && cargo
          candidate = environment.merge("RUSTUP_TOOLCHAIN" => name, "PATH" => [File.dirname(rustc), environment.fetch("PATH")].join(File::PATH_SEPARATOR))
          selected = probe(candidate, rustc, cargo, require_sources: require_sources)
          return selected if selected
        end
      end
      raise ArgumentError, "The REPL needs an installed Rust 1.98+ toolchain with rust-src. Run rustyrb setup if Rust is missing, then rustup toolchain install #{TESTED_RUST} --profile minimal and rustup component add rust-src --toolchain #{TESTED_RUST}. Discovery did not install tools or change your default."
    end

    def probe(environment, rustc, cargo, require_sources:)
      return unless rustc && cargo && File.executable?(rustc) && File.executable?(cargo)
      out, _, status = Open3.capture3(environment, rustc, "--version")
      version = out[/\Arustc (\d+\.\d+\.\d+)/, 1]
      return unless status.success? && version && Gem::Version.new(version) >= MINIMUM_RUST
      _, _, status = Open3.capture3(environment, cargo, "--version")
      return unless status.success?
      root, _, status = Open3.capture3(environment, rustc, "--print", "sysroot")
      return unless status.success?
      return if require_sources && !File.directory?(File.join(root.strip, "lib/rustlib/src/rust/library"))
      Selection.new(environment: environment, rust_version: version, rustc: rustc, cargo: cargo, sysroot: root.strip)
    rescue SystemCallError
      nil
    end

    def rustup_binary(environment, rustup, toolchain, binary)
      out, _, status = Open3.capture3(environment, rustup, "which", "--toolchain", toolchain, binary)
      path = out.strip
      path if status.success? && File.file?(path) && File.executable?(path)
    end

    def checkout_engines
      return [] unless File.file?(File.join(@checkout, "rustyruby.gemspec"))
      target = self.class.host_target
      return [] unless target
      paths = Dir[File.join(@checkout, "reference/evcxr-tools/evcxr-v0.23.*-#{target}/evcxr")]
      paths.filter_map do |path|
        version = File.basename(File.dirname(path))[/v(0\.23\.\d+)/, 1]
        [Gem::Version.new(version), path] if version
      end.sort.reverse.map(&:last)
    end
  end
end
