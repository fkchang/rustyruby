require "io/wait"

class ProcessStream
  Event = Struct.new(:kind, :text, :exit_code, :signal_number) do
    def initialize(kind, text, exit_code, signal_number)
      super(kind, text, kind == "exit" ? exit_code : -1, kind == "signal" ? signal_number : -1)
    end
  end

  def self.command(executable)
    Command.new(executable)
  end

  class Command
    def initialize(executable)
      @executable = executable
      @arguments = []
      @environment = {}
    end

    def arg(value)
      @arguments << value
      self
    end

    def cwd(directory)
      @directory = directory
      self
    end

    def env(name, value)
      @environment[name] = value
      self
    end

    def unset_env(name)
      @environment[name] = nil
      self
    end

    def start
      reader, writer = IO.pipe
      options = {in: File::NULL, out: writer, err: writer, pgroup: true}
      options[:chdir] = @directory if @directory
      pid = Process.spawn(@environment, [@executable, @executable], *@arguments, **options)
      writer.close
      Handle.new(pid, reader)
    rescue SystemCallError, ArgumentError => error
      reader&.close
      writer&.close
      Handle.new(nil, nil, error.message)
    end
  end

  class Handle
    DRAIN_GRACE = 0.5

    def initialize(pid, reader, spawn_error = nil)
      @pid = pid
      @reader = reader
      @queue = Queue.new
      @spawn_error = spawn_error
      @reader_done = pid.nil?
      @terminal_sent = false
      @stopped = false
      @status = nil
      @exited_at = nil
      @thread = Thread.new { read_lines } if reader
    end

    def poll
      return Event.new("closed", "", 0, 0) if @terminal_sent
      return terminal_or_closed if @spawn_error

      observe_exit
      if @exited_at && !@reader_done && monotonic - @exited_at >= DRAIN_GRACE
        @stopped = true
      end
      event = @queue.pop(true) rescue nil
      return event if event
      return Event.new("pending", "", 0, 0) unless @reader_done && @status

      event = @queue.pop(true) rescue nil
      return event if event

      terminal_or_closed
    end

    def wait
      return if @status || !@pid
      _, @status = Process.waitpid2(@pid)
      @exited_at ||= monotonic
      nil
    end

    def cancel
      return if !@pid || @status
      report_signal_error(signal_group("TERM"))
      sleep DRAIN_GRACE
      report_signal_error(signal_group("KILL"))
      deadline = monotonic + DRAIN_GRACE
      until @status || monotonic >= deadline
        observe_exit
        sleep 0.01 unless @status
      end
      @queue << Event.new("cleanup_error", "child did not exit after KILL", 0, 0) unless @status
    end

    def close
      return if @closed
      cancel if @pid && !@status
      @stopped = true
      @thread&.join(DRAIN_GRACE + 0.1)
      @reader&.close unless @reader&.closed?
      @closed = true
      nil
    end

    private

    def read_lines
      buffer = +"".b
      loop do
        if @stopped
          flush_line(buffer)
          @queue << Event.new("read_error", "output pipe closed before EOF", 0, 0)
          break
        end
        chunk = @reader.read_nonblock(16_384, exception: false)
        case chunk
        when :wait_readable then IO.select([@reader], nil, nil, 0.01)
        when nil
          flush_line(buffer)
          break
        else
          buffer << chunk
          while (at = buffer.index("\n"))
            line = buffer.slice!(0, at + 1).delete_suffix("\n").delete_suffix("\r")
            @queue << Event.new("line", line.scrub, 0, 0)
          end
        end
      end
    rescue IOError, SystemCallError => error
      flush_line(buffer)
      @queue << Event.new("read_error", error.message, 0, 0)
    ensure
      @reader.close unless @reader.closed?
      @reader_done = true
    end

    def flush_line(buffer)
      @queue << Event.new("line", buffer.scrub, 0, 0) unless buffer.empty?
    end

    def observe_exit
      return if @status || !@pid
      _, status = Process.waitpid2(@pid, Process::WNOHANG)
      if status
        @status = status
        @exited_at = monotonic
      end
    end

    def signal_group(signal)
      Process.kill(signal, -@pid)
      nil
    rescue Errno::ESRCH, Errno::EPERM => error
      error
    end

    def report_signal_error(error)
      @queue << Event.new("cleanup_error", error.message, 0, 0) if error
    end

    def terminal_or_closed
      return Event.new("closed", "", 0, 0) if @terminal_sent
      @terminal_sent = true
      return Event.new("spawn_error", @spawn_error, 0, 0) if @spawn_error
      return Event.new("signal", "", 0, @status.termsig) if @status.signaled?
      Event.new("exit", "", @status.exitstatus, 0)
    end

    def monotonic
      Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end
  end
end
