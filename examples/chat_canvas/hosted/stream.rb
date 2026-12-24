require 'base64'
require_relative 'herdr_core'

# hc owns the PTY. The app holds just an attach stream. Return flow-control
# credit on the next pull, after xterm has consumed the previous bytes.
class TerminalStream
  # Programs send these around an update that should appear all at once.
  START, FINISH = "\e[?2026h".b, "\e[?2026l".b
  LONGEST = 0.1

  def initialize(core, address)
    @writes = Mutex.new
    @pulls = Mutex.new
    @bytes = Queue.new
    @reader = Thread.new do
      core.connect do |connection|
        input, output = connection.framed
        @input = input
        write(0, 0, JSON.generate(jsonrpc: '2.0', id: 2, method: 'terminal.attach',
                                  params: {terminal: address, cols: 85, rows: 35, history: 500}))
        loop do
          channel, kind, size = output.read(9).unpack('L<CL<')
          raise 'Oversized frame' if size > 16 * 1024 * 1024
          data = output.read(size)
          if channel.zero?
            response = JSON.parse(data)
            raise 'Attach failed' if response['error']
            @channel = response.dig('result','channel') if response['id'] == 2
          elsif channel == @channel
            break if kind == 2
            @bytes << data if kind.zero? && !data.empty?
          end
        end
      end
    rescue StandardError => e
      warn "Terminal stream closed (#{e.class})"
    ensure
      @bytes.close
    end
  end

  def pull
    @pulls.synchronize do
      if @credit && !@bytes.closed?
        write(@channel, 1, [@credit].pack('L<'))
        @credit = nil
      end
      data = @bytes.pop(timeout: 0.4)
      return {closed: true} if !data && @bytes.closed?
      return {attached: !!@channel} unless data
      data = gather(data)
      @credit = data.bytesize
      {attached: true, bytes: Base64.strict_encode64(data)}
    end
  rescue IOError, Errno::EPIPE
    {closed: true}
  end

  def push(body)
    raise IOError unless @channel && !@bytes.closed?
    if body['size']
      cols, rows = body.fetch('size')
      raise ArgumentError unless [cols,rows].all? { |n| n.is_a?(Integer) && n.between?(2, 800) }
      write(@channel, 3, [cols,rows].pack('S<S<'))
    else
      write(@channel, 0, Base64.strict_decode64(body.fetch('bytes')))
    end
  end

  def close
    @reader.kill.join
  end

  private

  # Programs write a screen in small pieces. Sending each alone costs a request
  # and shows half-drawn screens, so send all that is here. If the program marked
  # an update as unfinished, wait briefly for the rest, up to LONGEST in total.
  # Scan each piece once, with enough of the last one to find a split marker. A
  # long slice would share the buffer's memory and make Ruby copy it on append.
  def gather(data)
    data = data.b
    deadline = now + LONGEST
    unfinished = false
    recent = data
    while data.bytesize < 1024 * 1024
      start, finish = recent.rindex(START), recent.rindex(FINISH)
      unfinished = (start || -1) > (finish || -1) if start || finish
      remaining = deadline - now
      break if remaining <= 0
      more = @bytes.pop(timeout: unfinished ? [remaining, 0.02].min : 0)
      break unless more
      recent = (data.byteslice(1 - START.bytesize..) || data) + more
      data << more
    end
    data
  end

  def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)

  def write(channel, kind, data)
    @writes.synchronize { @input.write([channel,kind,data.bytesize].pack('L<CL<') + data.b) }
  end
end
