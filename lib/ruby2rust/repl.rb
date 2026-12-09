require "tmpdir"
require "fileutils"
require_relative "repl_compiler"
require_relative "evcxr_process"

module Ruby2Rust
  class Repl
    def self.call(arguments)
      executable = nil
      parser = OptionParser.new do |options|
        options.on("--evcxr PATH") do |path|
          raise ArgumentError, "--evcxr specified more than once" if executable
          executable = File.expand_path(path)
        end
      end
      arguments.each do |argument|
        next unless argument.start_with?("--")
        raise OptionParser::InvalidOption, argument unless argument.split("=", 2).first == "--evcxr"
      end
      parser.parse!(arguments)
      raise ArgumentError, Commands::HELP.fetch("repl") unless arguments.empty?
      tools = Commands.toolchain.ensure!
      executable ||= tools.find("evcxr")
      unless executable && File.executable?(executable)
        raise ArgumentError, "Evcxr is required. Install evcxr_repl 0.23 and rust-src for Rust 1.98+, then run ruby2rust repl (or --evcxr PATH)."
      end
      version = tools.versions.fetch("rustc")[/\d+\.\d+\.\d+/]
      if Gem::Version.new(version) < Gem::Version.new("1.98.0")
        raise ArgumentError, "This Evcxr prototype needs Rust 1.98+. Select it with RUSTUP_TOOLCHAIN=1.98.1 and install rust-src for that toolchain."
      end
      engine_version, error, status = Open3.capture3(tools.environment, executable, "--version")
      unless status.success? && engine_version.match?(/\b0\.23\.\d+\b/)
        raise ArgumentError, "This prototype supports Evcxr 0.23.x; found #{engine_version.strip} #{error.strip}"
      end
      sysroot, error, status = Open3.capture3(tools.environment, tools.rustc, "--print", "sysroot")
      unless status.success? && File.directory?(File.join(sysroot.strip, "lib/rustlib/src/rust/library"))
        raise ArgumentError, "Rust sources are required. Run rustup component add rust-src for the selected toolchain. #{error.strip}"
      end
      Dir.mktmpdir("ruby2rust-repl-") do |directory|
        config = File.join(directory, "evcxr-config")
        FileUtils.mkdir_p(config)
        environment = tools.environment.merge("EVCXR_CONFIG_DIR" => config, "NO_COLOR" => "1")
        new(executable, environment, File.join(directory, "session.rb")).run
      end
    rescue EvcxrProcess::Error => error
      raise ArgumentError, "Evcxr startup failed: #{error.message}"
    end

    def initialize(executable, environment, source, input: $stdin, output: $stdout, errors: $stderr)
      @executable, @environment, @source = executable, environment, source
      @input, @output, @errors = input, output, errors
    end

    def run
      @errors.puts "Starting the scalar Ruby/Evcxr prototype; use puts to display values. First evaluation may compile dependencies."
      reset
      buffer = +""
      loop do
        if @input.tty?
          @output.print(buffer.empty? ? "r2r> " : " ... ")
          @output.flush
        end
        line = @input.gets
        break unless line
        line.force_encoding(Encoding::UTF_8)
        unless line.valid_encoding?
          @errors.puts "REPL input must be valid UTF-8."
          buffer = +""
          next
        end
        if buffer.empty? && line.strip.start_with?(":")
          case line.strip
          when ":quit", ":exit" then break
          when ":reset" then reset; @output.puts "Session reset; previous statements will not be replayed."
          when ":rust" then @output.puts @compiler.last_rust
          else @errors.puts "Commands: :rust, :reset, :quit"
          end
          next
        end
        buffer << line
        next if @compiler.incomplete?(buffer)
        submit(buffer)
        buffer = +""
      end
      @errors.puts "Incomplete Ruby input discarded." unless buffer.empty?
    rescue Interrupt
      @errors.puts "Session interrupted; native state discarded."
    ensure
      @backend&.close
    end

    private

    def reset
      @backend&.close
      @backend = EvcxrProcess.new(@executable, @environment)
      @compiler = ReplCompiler.new(@source)
    end

    def submit(input)
      cell = @compiler.prepare(input)
      @output.print(@backend.evaluate(cell.rust)) unless cell.rust.empty?
      @output.flush
      @compiler.commit(cell)
    rescue Unsupported => error
      @errors.puts error.message
    rescue EvcxrProcess::Error => error
      @errors.puts "Native evaluation failed: #{error.message}\nSession reset; prior effects are not undone or replayed."
      reset
    end
  end
end
