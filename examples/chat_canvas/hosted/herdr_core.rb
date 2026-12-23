require 'json'
require 'open3'
require 'timeout'

# One synchronous client per connection. Use a separate connection for
# events.subscribe because a plain subscriber can only receive notifications.
class HerdrCore
  class Error < StandardError; end

  def initialize(session:, env: {})
    raise ArgumentError unless session.match?(/\A[a-z0-9_-]+\z/)
    @session = session
    @env = env
  end

  def connect
    Open3.popen2(@env, 'hc', 'connect', '--session', @session) do |input, output, process|
      begin
        yield Connection.new(input, output)
      ensure
        input.close
        output.close
        Process.kill('TERM', process.pid) unless process.join(1)
      end
    end
  end

  class Connection
    def initialize(input, output)
      @input, @output = input, output
      @id = 0
    end

    def call(method, **params)
      @id += 1
      @input.puts JSON.generate(jsonrpc: '2.0', id: @id, method: method, params: params)
      reply = receive
      raise Error, 'Unexpected response id' unless reply['id'] == @id
      raise Error, reply['error'].fetch('message') if reply['error']
      reply.fetch('result')
    end

    def framed
      @input.binmode
      @output.binmode
      call('hello', generation: 1, framed: true)
      [@input, @output]
    end

    def receive
      line = Timeout.timeout(20) { @output.gets }
      raise Error, 'Core disconnected' unless line
      JSON.parse(line)
    end

    def start(*argv, cwd:, labels: {})
      raise ArgumentError, 'Expected an absolute executable path' unless argv.first&.start_with?('/')
      call('terminal.run', argv: argv, cwd: cwd, labels: labels, no_parent: true, no_notify: true).fetch('address')
    end

    def get(address) = call('terminal.get', terminal: address)
    def read(address) = call('terminal.read', terminal: address, lines: 30).fetch('text')
    def submit(address, text) = call('terminal.send', terminal: address, text: text)
    def watch(address) = call('events.subscribe', terminal: address)
  end
end
