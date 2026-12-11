require "reline"
require "json"
require "fileutils"

module RustyRuby
  class ReplLineEditor
    LIMIT = 1_000

    def initialize(input, output, errors, &completion)
      @errors = errors
      base = ENV.fetch("XDG_STATE_HOME", File.join(Dir.home, ".local", "state"))
      @history = File.join(base, "rustyruby", "repl-history.jsonl")
      source = File.file?(@history) ? @history : File.join(base, "ruby2rust", "repl-history.jsonl")
      @inherited_history = []
      Reline.input = input
      Reline.output = output
      Reline.completion_proc = completion
      Reline.completion_append_character = nil
      Reline.completer_word_break_characters = " \t\n`><=;|&{([,+-*/%!"
      Reline.emacs_editing_mode
      Reline.prompt_proc = ->(lines) { lines.each_index.map { |index| index.zero? ? "rustyrb> " : " ... " } }
      Reline::HISTORY.clear
      if File.file?(source)
        history = entries(File.read(source)).last(LIMIT)
        @inherited_history = history if source != @history
        history.each { |line| Reline::HISTORY << line }
      end
    rescue SystemCallError => error
      @errors.puts "History unavailable: #{error.message}"
    end

    def read(&complete)
      value = Reline.readmultiline("rustyrb> ", false, &complete)
      save(value) if value && !value.strip.empty? && !ReplCompletion::COMMANDS.include?(value.strip)
      value && value + "\n"
    end

    private

    def entries(text)
      text.lines.filter_map do |line|
        entry = JSON.parse(line)
        entry if entry.is_a?(String)
      rescue JSON::ParserError
        nil
      end
    end

    def save(value)
      Reline::HISTORY << value
      FileUtils.mkdir_p(File.dirname(@history), mode: 0700)
      File.open(@history, File::RDWR | File::CREAT, 0600) do |file|
        file.flock(File::LOCK_EX)
        history = entries(file.read)
        history = @inherited_history if history.empty?
        history = (history + [value]).last(LIMIT)
        file.rewind
        file.truncate(0)
        file.write(history.map { |line| JSON.generate(line) }.join("\n") + "\n")
        @inherited_history = []
      end
    rescue SystemCallError => error
      @errors.puts "Could not save history: #{error.message}"
    end
  end
end
