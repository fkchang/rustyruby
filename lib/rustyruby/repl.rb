require "tmpdir"
require "fileutils"
require_relative "repl_compiler"
require_relative "evcxr_process"
require_relative "repl_line_editor"
require_relative "repl_environment"

module RustyRuby
  class Repl
    def self.call(arguments)
      raise ArgumentError, "The REPL prototype currently requires a POSIX environment." if Gem.win_platform?
      executable = nil
      backtrace = false
      parser = OptionParser.new do |options|
        options.on("--rust-backtrace") { backtrace = true }
        options.on("--evcxr PATH") do |path|
          raise ArgumentError, "--evcxr specified more than once" if executable
          executable = File.expand_path(path)
        end
      end
      arguments.each do |argument|
        next unless argument.start_with?("--")
        raise OptionParser::InvalidOption, argument unless %w[--evcxr --rust-backtrace].include?(argument.split("=", 2).first)
      end
      parser.parse!(arguments)
      raise ArgumentError, Commands::HELP.fetch("repl") unless arguments.empty?
      selected = ReplEnvironment.new(Commands.toolchain).resolve(executable: executable)
      executable = selected.executable
      Dir.mktmpdir("rustyruby-repl-") do |directory|
        config = File.join(directory, "evcxr-config")
        FileUtils.mkdir_p(config)
        environment = selected.environment.merge("EVCXR_CONFIG_DIR" => config, "NO_COLOR" => "1")
        new(executable, environment, File.join(directory, "session.rb"), backtrace: backtrace).run
      end
    rescue EvcxrProcess::Error => error
      raise ArgumentError, "Evcxr startup failed: #{error.message}"
    end

    def initialize(executable, environment, source, input: $stdin, output: $stdout, errors: $stderr, backtrace: false)
      @executable, @environment, @source = executable, environment, source
      @input, @output, @errors = input, output, errors
      @backtrace = backtrace
    end

    def run
      @errors.puts "Starting Ruby/Evcxr. Results print after =>; _ holds the last result. Commands: \\rust, \\reset, \\quit."
      reset
      if @input.tty?
        editor = ReplLineEditor.new(@input, @output, @errors) do |target, preceding|
          @compiler.completion.candidates(target, preceding)
        end
      end
      buffer = +""
      loop do
        line = editor ? editor.read { |text| !@compiler.incomplete?(text + "\n") } : @input.gets
        break unless line
        line.force_encoding(Encoding::UTF_8)
        unless line.valid_encoding?
          @errors.puts "REPL input must be valid UTF-8."
          buffer = +""
          next
        end
        if buffer.empty? && ReplCompletion::COMMANDS.include?(line.strip)
          case line.strip
          when "\\quit", "\\exit" then break
          when "\\reset" then reset; @output.puts "Session reset; previous statements will not be replayed."
          when "\\rust" then @output.puts @compiler.last_rust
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
      terminal = @output.tty?
      color = terminal && !ENV.key?("NO_COLOR") && ENV["TERM"] != "dumb"
      environment = @environment.merge("RUSTYRUBY_REPL_TTY" => terminal ? "1" : "0", "RUSTYRUBY_REPL_COLOR" => color ? "1" : "0")
      @backend = EvcxrProcess.new(@executable, environment, backtrace: @backtrace, color: color)
      @compiler = ReplCompiler.new(@source)
    end

    def submit(input)
      cell = @compiler.prepare(input)
      @output.print(@backend.evaluate(cell.rust)) unless cell.rust.empty?
      @output.flush
      @compiler.commit(cell)
    rescue Unsupported => error
      @errors.puts error.message
    rescue EvcxrProcess::Panic => error
      if @backtrace
        @errors.puts "Rust backend output:\n#{error.output}" unless error.output.empty?
      else
        @output.print(error.output)
        @output.flush
      end
      @errors.puts @compiler.runtime_diagnostic(error, cell)
      @errors.puts "Session reset; prior effects are not undone or replayed."
      @errors.puts "Use --rust-backtrace when starting the REPL for native details." unless @backtrace
      reset
    rescue EvcxrProcess::Error => error
      @errors.puts "Native evaluation failed: #{error.message}\nSession reset; prior effects are not undone or replayed."
      reset
    end
  end
end
