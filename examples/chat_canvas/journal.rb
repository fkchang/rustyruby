require 'json'
require 'time'
require 'fileutils'

# Kiln-compatible journal format. Only the viewer writes the projection.
# Hook/MCP records have their own shared, append-only file.
module Journal
  class Error < StandardError; end
  class Session
    def initialize(id)
      raise ArgumentError unless /\A[\w-]+\z/.match?(id)
      root = File.join(ENV.fetch('RUSTYCANVAS_HOME'), 'sessions')
      FileUtils.mkdir_p(root, mode: 0700)
      @path = File.join(root, "#{id}.jsonl")
      @lock = File.open(File.join(root, "#{id}.lock"), 'a', 0600)
      return if @lock.flock(File::LOCK_EX | File::LOCK_NB)
      release
      raise Error, 'Session already open'
    end

    def release = @lock.close

    def events
      reader = Lines.new(@path, strict: true)
      rows = reader.more
      # A crash can leave a partial final record. Never concatenate it to the next.
      File.truncate(@path, reader.offset) if File.size?(@path).to_i > reader.offset
      rows
    end

    def append(type, **fields)
      event = {'ts'=>Time.now.utc.iso8601(3), 'type'=>type}.merge(fields.transform_keys(&:to_s))
      File.open(@path, 'a', 0600) { |io| io.write(JSON.generate(event) + "\n") }
      event
    end
  end
end
module Journal
  # A file of JSON lines read a piece at a time: #more returns the lines
  # completed since the last call, reading only the bytes added since then,
  # and leaves a half-written last line for the next call. A file that
  # shrank (it was replaced) is read again from the top, and #restarted?
  # says so. A line that is not JSON is skipped, or raises with strict.
  class Lines
    attr_reader :offset

    def initialize(path, strict: false)
      @path = path
      @strict = strict
      @offset = 0
      @restarted = false
    end

    def restarted? = @restarted

    def more
      size = File.size?(@path).to_i
      @restarted = size < @offset
      @offset = 0 if @restarted
      return [] if size == @offset

      chunk = File.open(@path, "rb") do |f|
        f.seek(@offset)
        f.read(size - @offset)
      end
      complete = chunk[0..chunk.rindex("\n").to_i] if chunk.include?("\n")
      return [] unless complete

      @offset += complete.bytesize
      complete.force_encoding(Encoding::UTF_8).each_line.filter_map { |line| parse(line) }
    end

    private

    def parse(line)
      JSON.parse(line)
    rescue JSON::ParserError => e
      raise Error, "#{@path} has a line that is not JSON (#{e.message[0, 80]})" if @strict

      nil
    end
  end
end
