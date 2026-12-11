require "tmpdir"
require_relative "toolchain"
require_relative "application"
require_relative "repl_environment"
require_relative "evcxr_process"

module RustyRuby
  class Setup
    INSTALLER_URL = "https://sh.rustup.rs"

    def initialize(toolchain = Toolchain.new, input: $stdin, output: $stderr)
      @toolchain = toolchain
      @input = input
      @output = output
    end

    def run(yes: false, repl: true)
      @output.puts "Checking rustyruby development tools..."
      report
      install(yes: yes) unless @toolchain.ready?
      verify
      setup_repl(yes: yes) if repl
      @output.puts "Ready: compile, run, and test with rustyrb."
      true
    end

    def doctor
      @output.puts "rustyrb doctor (no installation or configuration changes)"
      report
      return false unless @toolchain.ready?
      verify
      true
    end

    def report
      @toolchain.refresh
      @output.puts "Ruby: #{RUBY_VERSION}"
      @toolchain.versions.each_value { |version| @output.puts "Found: #{version}" }
      @toolchain.problems.each { |problem| @output.puts "Needs attention: #{problem}" }
      @output.puts "Explicit selection: #{@toolchain.explicit_selection}" if @toolchain.explicit_selection
      @output.puts "LLDB (optional): #{@toolchain.find('lldb') || 'not found; compilation and tests do not need it'}"
    end

    def verify
      @output.puts "Verifying native linking, execution, and a compiled spec (temporary files only)..."
      Dir.mktmpdir("rustyruby-setup-") do |directory|
        source = File.join(directory, "hello.rb")
        File.write(source, "puts \"rustyruby-ready\"\n")
        output = compile_and_run(Commands.program(source), directory, "hello")
        raise Toolchain::Error, "native program produced unexpected output: #{output.inspect}" unless output == "rustyruby-ready\n"
        source = File.join(directory, "setup_spec.rb")
        File.write(source, <<~RUBY)
          require "minitest/autorun"
          describe "Setup" do
            it("runs a native assertion") { assert_equal 2, 1 + 1 }
          end
        RUBY
        compiled = Application.new(source, tests: true).compile
        output = compile_and_run(compiled, directory, "spec", test: true)
        raise Toolchain::Error, "native test did not report one passing test" unless output.include?("1 passed")
      end
      @output.puts "Passed: native program and spec. Cargo is available; no crates were downloaded for these checks."
    end

    private

    def setup_repl(yes:)
      unless RbConfig::CONFIG.fetch("host_os").match?(/darwin|linux/)
        raise Toolchain::Error, "REPL setup currently supports macOS and Linux. Use rustyrb setup --no-repl for compilation only."
      end
      resolver = ReplEnvironment.new(@toolchain)
      selected = repl_rust(resolver, yes: yes)
      sources_missing = !File.directory?(File.join(selected.sysroot, "lib/rustlib/src/rust/library"))
      backend_missing = false
      begin
        resolver.resolve_backend(selected)
      rescue ArgumentError => error
        raise Toolchain::Error, error.message if resolver.backend_override
        backend_missing = true
      end
      if sources_missing || backend_missing
        rustup, name = source_toolchain(selected) if sources_missing
        @output.puts "REPL setup will add rust-src to #{name}." if sources_missing
        if backend_missing
          @output.puts "REPL setup will build Evcxr #{ReplEnvironment::BACKEND_VERSION} with Cargo in #{resolver.install_root}."
          @output.puts "The first build may take several minutes. Existing Evcxr tools and the global Rust default are preserved."
        end
        confirm(prompt: "Install the missing REPL tools? [Y/n] ", purpose: "REPL") unless yes
        run_install(rustup, "component", "add", "rust-src", "--toolchain", name, environment: selected.environment) if sources_missing
        if backend_missing
          run_install(selected.cargo, "install", "--locked", "--version", ReplEnvironment::BACKEND_VERSION,
                      "--root", resolver.install_root, "evcxr_repl", environment: selected.environment)
        end
      end
      verify_repl(resolver.resolve)
      @output.puts "Ready: start the REPL with rustyrb repl."
    rescue ArgumentError, EvcxrProcess::Error => error
      raise Toolchain::Error, "REPL setup failed: #{error.message}"
    end

    def repl_rust(resolver, yes:)
      resolver.rust_selection(require_sources: false)
    rescue ReplEnvironment::ExplicitSelectionError => error
      raise Toolchain::Error, error.message
    rescue ArgumentError
      @output.puts "The REPL needs Rust #{ReplEnvironment::MINIMUM_RUST} or newer; preparing the tested toolchain."
      install(yes: yes)
      resolver.rust_selection(require_sources: false)
    end

    def source_toolchain(selected)
      rustup = @toolchain.find("rustup")
      raise Toolchain::Error, "Adding rust-src requires rustup. Install sources for your selected Rust manually, then rerun rustyrb setup." unless rustup
      out, err, status = Open3.capture3(selected.environment, rustup, "show", "active-toolchain")
      raise Toolchain::Error, "Cannot identify the Rust toolchain for rust-src: #{out}#{err}" unless status.success?
      name = out.split.first
      raise Toolchain::Error, "rustup did not report an active toolchain for rust-src" unless name
      path, err, status = Open3.capture3(selected.environment, rustup, "which", "--toolchain", name, "rustc")
      unless status.success? && File.directory?(selected.sysroot) && File.exist?(path.strip) &&
             File.realpath(File.join(File.dirname(path.strip), "..")) == File.realpath(selected.sysroot)
        raise Toolchain::Error, "rustup does not manage the selected Rust compiler. Install its rust-src manually, then rerun rustyrb setup. #{err.strip}"
      end
      [rustup, name]
    end

    def verify_repl(selected)
      @output.puts "Verifying Evcxr #{selected.engine_version} with Rust #{selected.rust_version}..."
      Dir.mktmpdir("rustyruby-repl-setup-") do |directory|
        backend = nil
        begin
          backend = EvcxrProcess.new(selected.executable, selected.environment.merge("EVCXR_CONFIG_DIR" => directory, "NO_COLOR" => "1"))
          output = backend.evaluate('println!("rustyruby-repl-ready");')
          raise Toolchain::Error, "Evcxr did not produce the expected result: #{output.inspect}" unless output.strip == "rustyruby-repl-ready"
        ensure
          backend&.close
        end
      end
    end

    def install(yes:)
      if @toolchain.explicit_selection
        raise Toolchain::Error, "Fix the explicitly selected Rust toolchain first (#{@toolchain.explicit_selection}). rustyruby will not replace it."
      end
      unless RbConfig::CONFIG.fetch("host_os").match?(/darwin|linux/)
        raise Toolchain::Error, "Automatic installation currently supports macOS and Linux. Install Rust from https://rustup.rs, then rerun rustyrb setup. On Windows, also install MSVC build tools."
      end
      rustup = @toolchain.find("rustup")
      curl = @toolchain.find("curl") unless rustup
      raise Toolchain::Error, "Automatic setup needs curl. Install Rust from https://rustup.rs, then rerun rustyrb setup." unless rustup || curl
      @output.puts "Setup will install Rust #{Toolchain::INSTALL_RUST} through rustup (minimal profile)."
      @output.puts "It preserves existing global defaults and shell profiles; rustyruby will remember its own selection."
      @output.puts "Rust files: #{ENV.fetch('RUSTUP_HOME', File.join(Dir.home, '.rustup'))}; Cargo tools: #{@toolchain.cargo_home}"
      confirm unless yes
      unless rustup
        Dir.mktmpdir("rustyruby-install-") do |directory|
          installer = File.join(directory, "rustup-init.sh")
          run_install(curl, "--proto", "=https", "--tlsv1.2", "-fLsS", "--output", installer, INSTALLER_URL)
          run_install("/bin/sh", installer, "-y", "--profile", "minimal", "--no-modify-path", "--default-toolchain", "none")
        end
        rustup = @toolchain.find("rustup")
        raise Toolchain::Error, "rustup installation did not provide rustup in #{@toolchain.cargo_home}/bin" unless rustup
      end
      run_install(rustup, "toolchain", "install", Toolchain::INSTALL_RUST, "--profile", "minimal", "--no-self-update")
      @toolchain.remember(Toolchain::INSTALL_RUST)
      raise Toolchain::Error, @toolchain.problems.join("\n") unless @toolchain.refresh
      @output.puts "rustyruby found the installed tools; no shell restart or PATH edit is needed for rustyruby."
    end

    def confirm(prompt: "Install the required Rust toolchain? [Y/n] ", purpose: "Rust")
      unless @input.tty?
        raise Toolchain::Error, "#{purpose} setup needs permission to install. Run rustyrb setup in a terminal, or rustyrb setup --yes for unattended installation."
      end
      @output.print prompt
      @output.flush
      answer = @input.gets
      unless answer && ["", "y", "yes"].include?(answer.strip.downcase)
        raise Toolchain::Error, "#{purpose} installation declined; no changes were made for this step."
      end
    end

    def run_install(*command, environment: @toolchain.environment)
      @output.puts "Running #{File.basename(command.first)}; downloading/installing tools may take a few minutes..."
      status = nil
      Open3.popen2e(environment, [command.first, command.first], *command.drop(1)) do |input, output, waiter|
        input.close
        output.each_line { |line| @output.print(line); @output.flush }
        status = waiter.value
      end
      raise Toolchain::Error, "#{File.basename(command.first)} failed (#{status.exitstatus}); fix the reported problem and rerun rustyrb setup." unless status.success?
    end

    def compile_and_run(compiled, directory, name, test: false)
      source = File.join(directory, "#{name}.rs")
      binary = File.join(directory, Gem.win_platform? ? "#{name}.exe" : name)
      File.write(source, compiled.source)
      out, err, status = Open3.capture3(@toolchain.environment, @toolchain.rustc, "--edition=2021",
                                      * (test ? ["--test"] : []), source, "-o", binary)
      unless status.success?
        raise Toolchain::Error, "Native compile/link check failed:\n#{out}#{err}\n#{linker_help}"
      end
      out, err, status = Open3.capture3(@toolchain.environment, [binary, binary])
      raise Toolchain::Error, "Native #{name} execution failed:\n#{out}#{err}" unless status.success?
      out
    end

    def linker_help
      case RbConfig::CONFIG.fetch("host_os")
      when /darwin/ then "On macOS, install/repair Xcode Command Line Tools with: xcode-select --install"
      when /linux/ then "On Linux, install your distribution's C compiler/linker tools (for example build-essential on Debian/Ubuntu)."
      else "Install the platform's native linker/build tools; Windows MSVC targets require Visual Studio C++ Build Tools."
      end
    end
  end
end
