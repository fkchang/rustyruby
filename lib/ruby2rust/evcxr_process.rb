require "open3"
require "securerandom"

module Ruby2Rust
  class EvcxrProcess
    class Error < StandardError; end
    SUCCESS = "\u0091".b
    FAILURE = "\u0092".b
    PROMPT = ">> ".b
    TIMEOUT = 120
    MAX_OUTPUT = 1_048_576

    def initialize(executable, environment)
      @input, @output, @waiter = Open3.popen2e(environment, executable, "--disable-readline", "--ide-mode", "--opt", "0", pgroup: true)
      @buffer = +"".b
      read_until { @buffer.include?(PROMPT) }
      @buffer.clear
    rescue Error, Interrupt
      close
      raise
    end

    def evaluate(rust)
      token = "R2R_DONE_#{SecureRandom.hex(16)}"
      panic_token = "#{token}_PANIC"
      guard = <<~RUST
        struct R2rCellGuard { complete: bool }
        impl Drop for R2rCellGuard {
          fn drop(&mut self) { println!("{}", if self.complete { "#{token}" } else { "#{panic_token}" }); }
        }
        let mut r2r_cell_guard = R2rCellGuard { complete: false };
      RUST
      # Generated literals escape newlines; one physical line is one Evcxr input.
      @input.puts((guard + rust + "\nr2r_cell_guard.complete = true; drop(r2r_cell_guard);").gsub("\n", " "))
      @input.flush
      status = nil
      prompt = nil
      completion = nil
      panicked = nil
      read_until do
        status = @buffer.index(SUCCESS) || @buffer.index(FAILURE)
        prompt = status && @buffer.index(PROMPT, status + SUCCESS.bytesize)
        completion = @buffer.index(token + "\n")
        panicked = @buffer.index(panic_token + "\n")
        status && prompt && (@buffer.byteslice(status, FAILURE.bytesize) == FAILURE || completion || panicked)
      end
      failed = @buffer.byteslice(status, FAILURE.bytesize) == FAILURE || panicked
      ranges = [[status, SUCCESS.bytesize], [prompt, PROMPT.bytesize]]
      ranges << [completion, token.bytesize + 1] if completion
      ranges << [panicked, panic_token.bytesize + 1] if panicked
      text = @buffer.dup
      ranges.sort_by(&:first).reverse_each { |offset, length| text.slice!(offset, length) }
      @buffer.clear
      text = text.force_encoding(Encoding::UTF_8).scrub.gsub(/\e\[[0-9;]*m/, "")
      raise Error, "#{panicked ? 'execution panicked. ' : ''}#{text.strip}" if failed
      text
    rescue Errno::EPIPE, IOError => error
      raise Error, "Evcxr connection closed: #{error.message}"
    end

    def close
      @input&.close unless @input&.closed?
      if @waiter && !@waiter.join(2)
        Process.kill("TERM", -@waiter.pid)
        Process.kill("KILL", -@waiter.pid) unless @waiter.join(2)
        @waiter.join
      end
      @output&.close unless @output&.closed?
    rescue Errno::ESRCH, IOError
      @output&.close unless @output&.closed?
    end

    private

    def read_until
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + TIMEOUT
      until yield
        remaining = deadline - Process.clock_gettime(Process::CLOCK_MONOTONIC)
        unless remaining.positive? && IO.select([@output], nil, nil, remaining)
          raise Error, "Evcxr did not complete within #{TIMEOUT}s; the session must be reset"
        end
        @buffer << @output.readpartial(4096)
        raise Error, "Evcxr output exceeded 1 MiB; the session must be reset" if @buffer.bytesize > MAX_OUTPUT
      end
    rescue EOFError
      raise Error, "Evcxr exited unexpectedly: #{@buffer.force_encoding(Encoding::UTF_8).scrub}"
    end
  end
end
