require "io/console"
require "json"
require "open3"
require "pty"
require "rbconfig"
require "tmpdir"
require "timeout"

module RatatuiTutorialChecks
  ROOT = File.expand_path("..", __dir__)
  CLI = [RbConfig.ruby, File.join(ROOT, "bin/ruby2rust")].freeze
  PLUGINS = {
    hello: {direct: %w[tutorial_ui], stream_weaver: %w[tutorial_stream_weaver]},
    counter: {direct: %w[tutorial_ui], stream_weaver: %w[tutorial_stream_weaver],
              error_handling: %w[tutorial_ui],
              error_handling_stream_weaver: %w[tutorial_stream_weaver]},
    multiple_files: {direct: %w[tutorial_ui], stream_weaver: %w[tutorial_stream_weaver]},
    json_editor: {direct: %w[ratatui tutorial_ui tutorial_editor],
                  stream_weaver: %w[tutorial_stream_weaver tutorial_editor]}
  }.freeze

  # A small terminal model lets assertions inspect the current frame. Ratatui
  # redraws only changed cells, so searching the latest PTY chunk is unsound.
  class Screen
    attr_reader :rows, :columns

    def initialize(rows, columns)
      resize(rows, columns)
      @row = @column = 0
    end

    def resize(rows, columns)
      @rows, @columns = rows, columns
      @cells = Array.new(rows) { Array.new(columns, " ") }
    end

    def snapshot
      @cells.map { |line| line.join.rstrip }.join("\n")
    end

    def feed(bytes)
      # Parse from the complete transcript, so an escape sequence or UTF-8
      # character split between reads cannot corrupt the terminal model.
      resize(@rows, @columns)
      @row = @column = 0
      bytes.dup.force_encoding(Encoding::UTF_8).scrub.scan(/\e\[[0-?]*[ -\/]*[@-~]|\e[^\[]|\r|\n|[^\e\r\n]+/m).each do |token|
        if token.start_with?("\e[")
          csi(token)
        elsif token == "\r"
          @column = 0
        elsif token == "\n"
          @row = [@row + 1, @rows - 1].min
        elsif !token.start_with?("\e")
          token.each_char do |char|
            @cells[@row][@column] = char if @row.between?(0, @rows - 1) && @column.between?(0, @columns - 1)
            @column += 1
            if @column >= @columns
              @column = 0
              @row = [@row + 1, @rows - 1].min
            end
          end
        end
      end
      self
    end

    private

    def csi(token)
      command = token[-1]
      values = token[2...-1].split(";").map(&:to_i)
      count = [values.first || 1, 1].max
      case command
      when "H", "f"
        @row = [(values[0] || 1) - 1, @rows - 1].min
        @column = [(values[1] || 1) - 1, @columns - 1].min
      when "G" then @column = [count - 1, @columns - 1].min
      when "d" then @row = [count - 1, @rows - 1].min
      when "A" then @row = [@row - count, 0].max
      when "B" then @row = [@row + count, @rows - 1].min
      when "C" then @column = [@column + count, @columns - 1].min
      when "D" then @column = [@column - count, 0].max
      when "J"
        @cells.each { |line| line.fill(" ") } if values.first == 2 || values.first == 3
      when "K"
        (@column...@columns).each { |col| @cells[@row][col] = " " } if values.empty? || values.first == 0
      end
    end
  end

  class Session
    attr_reader :output, :status

    def initialize(binary, *args, rows: 24, columns: 80, separate_stdout: false, env: {})
      @rows, @columns = rows, columns
      env = {"TERM" => "xterm-256color", "NO_COLOR" => nil}.merge(env)
      if separate_stdout
        @stdout_reader, stdout_writer = IO.pipe
        # PTY.spawn makes this terminal the child's controlling TTY, so
        # crossterm can query its dimensions even with stdout redirected.
        @master, @pty_writer, @pid = PTY.spawn(env, binary, *args, out: stdout_writer)
        stdout_writer.close
        @master.winsize = [rows, columns]
      else
        @master, slave = PTY.open
        slave.winsize = [rows, columns]
        @pid = Process.spawn(env, binary, *args, in: slave, out: slave, err: slave)
        slave.close
      end
      @output = +"".b
      @screen = Screen.new(rows, columns)
      @status = nil
    end

    def screen
      @screen.feed(@output).snapshot
    end

    def await(label, seconds: 8, &predicate)
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + seconds
      loop do
        current = screen
        return current if predicate.call(current, @output) && @output.end_with?("\e[?25l")
        remaining = deadline - Process.clock_gettime(Process::CLOCK_MONOTONIC)
        raise "timeout waiting for #{label}; first width=#{current.lines.first&.length}, " \
              "last=#{current.lines.last.inspect}; screen:\n#{current}\n" \
              "raw tail: #{@output.byteslice(-500, 500).inspect}" if remaining <= 0
        readable = IO.select([@master], nil, nil, remaining)
        next unless readable
        begin
          @output << @master.read_nonblock(16_384)
        rescue IO::WaitReadable
          next
        rescue EOFError, Errno::EIO
          raise "app exited before #{label}; screen:\n#{current}; output: #{@output.inspect}"
        end
      end
    end

    def key(sequence)
      (@pty_writer || @master).write(sequence)
    end

    def resize(rows, columns)
      @rows, @columns = rows, columns
      @master.winsize = [rows, columns]
      @screen.resize(rows, columns)
      Process.kill("WINCH", @pid)
    end

    def finish(seconds: 8)
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + seconds
      loop do
        remaining = deadline - Process.clock_gettime(Process::CLOCK_MONOTONIC)
        raise "timeout waiting for process exit: #{@output.inspect}" if remaining <= 0
        if IO.select([@master], nil, nil, [remaining, 0.2].min)
          begin
            @output << @master.read_nonblock(16_384)
          rescue IO::WaitReadable
            next
          rescue EOFError, Errno::EIO
            break
          end
        end
        _pid, @status = Process.waitpid2(@pid, Process::WNOHANG)
        break if @status
      end
      _, @status = Process.waitpid2(@pid) unless @status
      @pid = nil
      raw = @output.dup.force_encoding(Encoding::UTF_8).scrub
      raise "alternate screen or cursor not restored: #{raw.inspect}" unless
        raw.include?("\e[?1049h") && raw.include?("\e[?1049l") && raw.include?("\e[?25h")
      if @stdout_reader
        @stdout_reader.read.force_encoding(Encoding::UTF_8).strip
      else
        raw.split("\e[?1049l", 2).last.gsub(/\e\[[0-?]*[ -\/]*[@-~]/, "").strip
      end
    end

    def close
      if @pid
        Process.kill("KILL", @pid) rescue nil
        Process.waitpid(@pid) rescue nil
      end
      @master.close unless @master.closed?
      @pty_writer&.close unless @pty_writer&.closed?
      @stdout_reader&.close unless @stdout_reader&.closed?
    end
  end

  def self.check(condition, message)
    raise message unless condition
  end

  def self.build(dir, lesson, style)
    source = File.join(ROOT, "examples/tutorials", lesson == :multiple_files ? "counter/multiple_files" : lesson.to_s,
                       "#{style}.rb")
    binary = File.join(dir, "#{lesson}-#{style}")
    return binary if File.executable?(binary)
    flags = PLUGINS.fetch(lesson).fetch(style).flat_map do |plugin|
      ["--plugin", File.join(ROOT, "examples/bindings", "#{plugin}.rb")]
    end
    command = [*CLI, "build", *flags, source, "--out", binary]
    out, err, status = Timeout.timeout(240) { Open3.capture3(*command) }
    check(status.success?, "build #{lesson}/#{style} failed: #{out}\n#{err}")
    binary
  end

  def self.with_session(binary, **options)
    session = Session.new(binary, **options)
    yield session
  ensure
    session&.close
  end

  def self.hello(binary)
    with_session(binary) do |app|
      initial = app.await("hello greeting") { |screen, _| screen.include?("hello world") }
      check(initial.lines.first.include?("hello world"), "greeting was not top-left: #{initial}")
      previous = app.output.bytesize
      app.resize(30, 96)
      resized = app.await("hello redraw after resize") do |screen, raw|
        raw.bytesize > previous && screen.include?("hello world")
      end
      app.key("x")
      app.finish
      check(app.status.success?, "hello exited unsuccessfully: #{app.output.inspect}")
      [initial, resized]
    end
  end

  def self.counter(binary)
    with_session(binary) do |app|
      states = []
      states << app.await("initial counter") { |screen, _| screen.include?("Value: 0") }
      app.key("\e[D") # Saturated decrement may produce no terminal diff.
      [["\e[C", "Value: 1"], ["\e[C", "Value: 2"],
       ["\e[D", "Value: 1"]].each do |key, expected|
        previous = app.output.bytesize
        app.key(key)
        states << app.await("counter #{expected}") do |screen, raw|
          screen.include?(expected) && raw.bytesize > previous
        end
        check(states.last.include?(expected), "counter did not show #{expected}: #{states.last}")
      end
      previous = app.output.bytesize
      app.resize(30, 96)
      states << app.await("counter resize") do |screen, raw|
        raw.bytesize > previous && screen.include?("Value: 1") && screen.lines.last&.include?("┛")
      end
      app.key("q")
      app.finish
      check(app.status.success?, "counter exited unsuccessfully: #{app.output.inspect}")
      states
    end
  end

  def self.json_editor(binary, choice: "y")
    with_session(binary, separate_stdout: true) do |app|
      states = []
      states << app.await("editor initial screen") do |screen, _|
        screen.include?("Create New Json") && app.output.include?("\e[?25l")
      end
      previous = app.output.bytesize
      app.resize(30, 96)
      states << app.await("editor resize") do |screen, raw|
        raw.byteslice(previous..)&.include?("\e[?25l") &&
          screen.include?("Create New Json") && screen.lines.first&.chomp&.length == 96
      end

      app.key("e")
      states << app.await("editor modal") { |screen, _| screen.include?("Enter a new key-value pair") }
      app.key("discardedX")
      states << app.await("editor key typing") { |screen, _| screen.include?("discardedX") }
      app.key("\x7f")
      states << app.await("editor key backspace") { |screen, _| screen.include?("discarded") && !screen.include?("discardedX") }
      app.key("\t")
      app.key("temporary")
      states << app.await("editor value typing") { |screen, _| screen.include?("temporary") }
      app.key("\e")
      states << app.await("editor edit cancel") do |screen, _|
        screen.include?("Normal Mode") && !screen.include?("discarded") &&
          !screen.include?("Enter a new key-value pair")
      end
      check(!states.last.include?("discarded"), "cancel retained unsaved entry: #{states.last}")

      app.key("e")
      reopened = app.await("editor second modal") do |screen, _|
        screen.include?("Enter a new key-value pair") && screen.include?("discarded") && screen.include?("temporary")
      end
      states << reopened
      app.key("\x7f" * "discarded".length)
      app.await("editor draft key cleared") { |screen, _| !screen.include?("discarded") }
      app.key("alpha")
      app.await("editor saved key") { |screen, _| screen.include?("alpha") }
      app.key("\r")
      app.key("\x7f" * "temporary".length)
      app.await("editor draft value cleared") { |screen, _| !screen.include?("temporary") }
      app.key("one")
      states << app.await("editor saved value") { |screen, _| screen.include?("one") }
      app.key("\r")
      states << app.await("editor entry accepted") { |screen, _| screen.include?("alpha") && screen.include?("one") && !screen.include?("Enter a new key-value pair") }

      # Saving the same key must overwrite it; JSON quoting handles UTF-8,
      # quotes and backslashes after the terminal has been restored.
      app.key("e")
      app.await("editor overwrite modal") { |screen, _| screen.include?("Enter a new key-value pair") }
      app.key("alpha\t")
      app.await("editor overwrite value focus") do |screen, _|
        screen.include?("Editing Json value") && screen.include?("alpha")
      end
      app.key("twoq\"β\\")
      states << app.await("editor escaped replacement value") { |screen, _| screen.include?("twoq\"β\\") }
      app.key("\r")
      states << app.await("editor overwrite committed") do |screen, _|
        screen.include?("alpha") && screen.include?("twoq\"β\\") && !screen.include?("Enter a new key-value pair")
      end

      app.key("q")
      states << app.await("editor exit prompt") do |screen, _|
        screen.include?("Would you like to output the buffer as json?")
      end
      app.key(choice)
      tail = app.finish
      check(app.status.success?, "editor exited unsuccessfully: #{app.output.inspect}")
      if choice == "y"
        parsed = JSON.parse(tail)
        check(parsed == {"alpha" => "twoq\"β\\"}, "saved JSON differs: #{parsed.inspect}")
      else
        check(tail.empty?, "discard printed data after terminal restore: #{tail.inspect}")
      end
      [states, tail]
    end
  end

  def self.counter_failure(binary, keys, expected)
    with_session(binary) do |app|
      app.await("error-handling counter initial frame") { |screen, _| screen.include?("Value: 0") }
      keys.each_with_index do |key, index|
        app.key(key)
        next if index == keys.size - 1
        app.await("error-handling counter value #{index + 1}") do |screen, _|
          screen.include?("Value: #{index + 1}")
        end
      end
      app.finish
      raw = app.output.dup.force_encoding(Encoding::UTF_8).scrub
      diagnostic = "terminal draw failed: #{expected}"
      check(!app.status.success?, "#{expected} exited successfully")
      check(raw.include?(diagnostic), "missing #{expected} diagnostic: #{raw.inspect}")
      check(raw.index("\e[?1049l") < raw.index(diagnostic),
            "#{expected} diagnostic appeared before terminal restoration")
    end
  end

  def self.counter_small(binary)
    with_session(binary, rows: 4, columns: 50) do |app|
      frame = app.await("complete 50x4 counter frame") do |screen, _|
        screen.include?("Value: 0") && screen.include?("Counter App Tutorial") &&
          screen.include?("Decrement <Left>") && screen.include?("Increment <Right>") &&
          screen.lines.last&.include?("┛")
      end
      lines = frame.lines.map(&:chomp)
      check(lines.size == 4 && lines.first.start_with?("┏") && lines[1].include?("Value: 0"),
            "counter layout differs at 50x4: #{frame.inspect}")
      raw = app.output.dup.force_encoding(Encoding::UTF_8).scrub
      check(raw.include?("\e[1m") && raw.match?(/\e\[38;5;3(?:;49)?m/) &&
            raw.match?(/\e\[38;5;4(?:;49)?m/),
            "counter title/value/key styles missing: #{raw.inspect}")
      app.key("q")
      app.finish
      check(app.status.success?, "50x4 counter did not exit cleanly")
      frame
    end
  end

  def self.multiple_files(binary)
    with_session(binary) do |app|
      states = []
      states << app.await("multi-file initial") do |screen, _|
        screen.include?("Counter: 0") && screen.include?("j / Right to increment")
      end
      app.key("j")
      states << app.await("multi-file increment") { |screen, _| screen.include?("Counter: 1") }
      app.key("k")
      states << app.await("multi-file decrement") { |screen, _| screen.include?("Counter: 0") }
      app.key("\e")
      app.finish
      check(app.status.success?, "multi-file counter did not exit cleanly")
      states
    end
  end

  def self.three_field_form(dir)
    source = File.join(dir, 'three_fields.rb')
    binary = File.join(dir, 'three_fields')
    File.write(source, <<~'RUBY')
      first = ''
      second = ''
      third = ''
      focus = 'first'
      tui 'Form' do
        view do |frame|
          text "#{focus} [#{first}|#{second}|#{third}]"
        end
        on_key('q', when: focus == 'second') { second = 'shortcut' }
        edit_fields first: :first, second: :second, third: :third, focus: :focus do
          on_submit { quit }
          on_cancel { quit }
        end
      end.run!
    RUBY
    plugin = File.join(ROOT, 'examples/bindings/stream_weaver.rb')
    out, err, status = Open3.capture3(*CLI, 'build', '--plugin', plugin, source, '--out', binary)
    check(status.success?, "three-field form failed to build: #{out}#{err}")
    with_session(binary) do |app|
      app.await("initial field") { |screen, _| screen.include?("first [||]") }
      app.key("a\tq\rc\t")
      app.await("Tab wraps to first field") { |screen, _| screen.include?("first [a|shortcut|c]") }
      app.key("X\x7f\r\r")
      app.await("Enter advances to last field") { |screen, _| screen.include?("third [a|shortcut|c]") }
      app.key("\r")
      app.finish
      check(app.status.success?, "three-field submit failed")
    end
  end

  def self.verify
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    selected = ENV["R2R_TUTORIAL_ONLY"]
    lessons = selected ? [selected.to_sym] : %i[hello counter json_editor]
    check((lessons - %i[hello counter json_editor]).empty?, "unknown tutorial: #{selected}")
    Dir.mktmpdir("ruby2rust-tutorials-") do |dir|
      lessons.each do |lesson|
        results = {}
        %i[direct stream_weaver].each do |style|
          binary = build(dir, lesson, style)
          results[style] = case lesson
                           when :hello then hello(binary)
                           when :counter then counter(binary)
                           when :json_editor
                             saved = json_editor(binary)
                             discarded_n = json_editor(binary, choice: "n")
                             discarded_q = json_editor(binary, choice: "q")
                             check(discarded_n.last.empty? && discarded_q.last.empty?,
                                   "editor discard branches printed JSON")
                             saved
                           end
        end
        unless results[:direct] == results[:stream_weaver]
          index = results[:direct].zip(results[:stream_weaver]).index { |a, b| a != b }
          raise "#{lesson} direct and StreamWeaver differ at stage #{index}:\n" \
                "direct: #{results[:direct][index].inspect}\n" \
                "DSL:    #{results[:stream_weaver][index].inspect}"
        end
        puts "#{lesson} direct and StreamWeaver PTY interactions matched."
      end
      three_field_form(dir) if selected.nil? || selected == "json_editor"
      if selected.nil? || selected == "counter"
        small = %i[direct stream_weaver].map { |style| counter_small(build(dir, :counter, style)) }
        check(small[0] == small[1], "counter 50x4 styled layouts differ")
        puts "Counter variants matched the styled 50x4 frame."
        errors = %i[error_handling error_handling_stream_weaver].map do |style|
          binary = build(dir, :counter, style)
          counter_failure(binary, ["\e[C", "\e[C", "\e[C"], "counter overflow")
          counter_failure(binary, ["\e[D"], "counter underflow")
          style
        end
        puts "#{errors.join(' and ')} restored the terminal on overflow and underflow."
        multi = %i[direct stream_weaver].map { |style| multiple_files(build(dir, :multiple_files, style)) }
        check(multi[0] == multi[1], "multi-file direct and StreamWeaver frames differ")
        puts "Multi-file counter matched through j/k/Esc interactions."
      end
    end
    elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
    puts "Tutorial PTY verification passed in #{format('%.1f', elapsed)}s."
  end
end

RatatuiTutorialChecks.verify if $PROGRAM_NAME == __FILE__
