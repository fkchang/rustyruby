require "tmpdir"
require_relative "toolchain"
require_relative "application"

module Ruby2Rust
  class Setup
    INSTALLER_URL = "https://sh.rustup.rs"

    def initialize(toolchain = Toolchain.new, input: $stdin, output: $stderr)
      @toolchain = toolchain
      @input = input
      @output = output
    end

    def run(yes: false)
      @output.puts "Checking ruby2rust development tools..."
      report
      install(yes: yes) unless @toolchain.ready?
      verify
      @output.puts "Ready: compile, run, and test with ruby2rust."
      true
    end

    def doctor
      @output.puts "ruby2rust doctor (no installation or configuration changes)"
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
      Dir.mktmpdir("ruby2rust-setup-") do |directory|
        source = File.join(directory, "hello.rb")
        File.write(source, "puts \"ruby2rust-ready\"\n")
        output = compile_and_run(Commands.program(source), directory, "hello")
        raise Toolchain::Error, "native program produced unexpected output: #{output.inspect}" unless output == "ruby2rust-ready\n"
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

    def install(yes:)
      if @toolchain.explicit_selection
        raise Toolchain::Error, "Fix the explicitly selected Rust toolchain first (#{@toolchain.explicit_selection}). ruby2rust will not replace it."
      end
      unless RbConfig::CONFIG.fetch("host_os").match?(/darwin|linux/)
        raise Toolchain::Error, "Automatic installation currently supports macOS and Linux. Install Rust from https://rustup.rs, then rerun ruby2rust setup. On Windows, also install MSVC build tools."
      end
      rustup = @toolchain.find("rustup")
      curl = @toolchain.find("curl") unless rustup
      raise Toolchain::Error, "Automatic setup needs curl. Install Rust from https://rustup.rs, then rerun ruby2rust setup." unless rustup || curl
      @output.puts "Setup will install Rust #{Toolchain::INSTALL_RUST} through rustup (minimal profile)."
      @output.puts "It preserves existing global defaults and shell profiles; ruby2rust will remember its own selection."
      @output.puts "Rust files: #{ENV.fetch('RUSTUP_HOME', File.join(Dir.home, '.rustup'))}; Cargo tools: #{@toolchain.cargo_home}"
      confirm unless yes
      unless rustup
        Dir.mktmpdir("ruby2rust-install-") do |directory|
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
      @output.puts "ruby2rust found the installed tools; no shell restart or PATH edit is needed for ruby2rust."
    end

    def confirm
      unless @input.tty?
        raise Toolchain::Error, "Rust setup needs permission to install. Run ruby2rust setup in a terminal, or ruby2rust setup --yes for unattended installation."
      end
      @output.print "Install the required Rust toolchain? [Y/n] "
      @output.flush
      answer = @input.gets
      unless answer && ["", "y", "yes"].include?(answer.strip.downcase)
        raise Toolchain::Error, "Installation declined; no setup changes were made."
      end
    end

    def run_install(*command)
      @output.puts "Running #{File.basename(command.first)}; downloading/installing tools may take a few minutes..."
      status = nil
      Open3.popen2e(@toolchain.environment, [command.first, command.first], *command.drop(1)) do |input, output, waiter|
        input.close
        output.each_line { |line| @output.print(line); @output.flush }
        status = waiter.value
      end
      raise Toolchain::Error, "#{File.basename(command.first)} failed (#{status.exitstatus}); fix the reported problem and rerun ruby2rust setup." unless status.success?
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
