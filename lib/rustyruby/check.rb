# frozen_string_literal: true

require_relative "cli_output"

module RustyRuby
  # One entry's actual compiler reads, including paths that failed to resolve.
  # Keep syntax trees only for the last pass. Type and ownership state is fresh.
  class CheckSources
    attr_reader :paths, :external

    def initialize
      @parsed = {}
      @paths = {}
      @versions = {}
    end

    def external!
      @external = true
    end

    def realpath(path)
      @versions[path] = version(path)
      @paths[path] = nil
      @paths[path] = File.realpath(path)
    end

    def parse_file(path)
      realpath(path) unless @paths.key?(path)
      bytes = File.binread(path)
      previous = @parsed[path]
      return previous if previous && previous.source.source.b == bytes

      @parsed[path] = Prism.parse(bytes, filepath: path)
    end

    def changed?
      @versions.any? { |path, saved| saved != version(path) }
    end

    def refresh
      @paths.clear
      @versions.clear
      @external = false
      yield
    ensure
      @parsed.delete_if { |path, _| !@paths[path] }
    end

    private

    # Detect atomic saves, retargeted links and edits that preserve file size.
    # Avoid reading every source and allocating its contents on idle polls.
    def version(path)
      stat = File.stat(path)
      [File.realpath(path), stat.dev, stat.ino, stat.size, stat.mtime, stat.ctime]
    rescue SystemCallError => error
      error.class
    end
  end

  class Check
    def self.call(arguments)
      flags, arguments = arguments.partition { |arg| %w[--watch --test --json].include?(arg) }
      plugins = Commands.parse_plugins(arguments)
      raise ArgumentError, Commands::HELP.fetch("check") unless arguments.one? && !arguments.first.start_with?("-")
      check = new(arguments.first, plugins: plugins, tests: flags.include?("--test"))
      check.run(watch: flags.include?("--watch"), json: flags.include?("--json"))
      exit 1 unless check.ok?
    rescue Interrupt
      exit 130
    end

    POLL_SECONDS = 0.05

    def run(watch:, json:)
      loop do
        if (change = poll)
          puts(json ? JSON.generate(change) : self.class.format_text(change))
          $stdout.flush
        end
        break unless watch
        sleep POLL_SECONDS
      end
    end

    def self.format_text(report)
      report[:entries].map do |row|
        error = row[:diagnostic]
        next "OK #{row[:entry]} (Ruby checks only)" unless error
        if CLIOutput.compact?
          message = error[:message].delete_suffix("; this call is not implemented for these arguments in rustyruby.")
          text = "#{error[:kind]} #{message}"
          edit = error[:repair]
          text += " | replace #{edit[:original].inspect} with #{edit[:replacement].inspect}" if edit
          next text
        end
        text = "rustyrb: #{error[:message]}"
        if (edit = error[:repair])
          text += "\nSuggested replacement for #{edit[:original].inspect}: #{edit[:replacement]}"
        end
        text
      end.join("\n")
    end

    # Selection is at entry-file granularity. A missing edge must never turn
    # into an empty run. Packages and plugins can read outside the Ruby graph.
    def self.select_tests(files, changed, plugins)
      dependencies = {}
      external = !plugins.empty?
      programs = files.to_h do |file|
        sources = CheckSources.new
        program = Commands.program(file, tests: true, plugins: plugins, sources: sources)
        dependencies[file] = sources.paths.values
        external ||= sources.external
        [file, program]
      end
      return programs if changed.empty?
      filter_tests(programs, dependencies, changed, external)
    end

    def self.filter_tests(programs, dependencies, changed, external)
      paths = changed.map { |file| File.realpath(file) }
      if external || !(paths - dependencies.values.flatten).empty?
        warn "rustyrb: cannot isolate changed sources, selecting all test files"
        return programs
      end
      programs.select { |file, _| dependencies.fetch(file).intersect?(paths) }
    rescue SystemCallError => error
      warn "rustyrb: #{error.message}, selecting all test files"
      programs
    end

    def initialize(entry, plugins: [], tests: false, &compile)
      @compile = compile
      @entry, @plugins, @tests = entry, plugins, tests
      @sources = {}
      @results = {}
    end

    def ok?
      !@results.empty? && @results.values.all? { |row| row[:ok] }
    end

    def poll(force: false)
      files = @tests ? Commands.test_files([@entry], allow_empty: true) : [@entry]
      return empty_suite if files.empty?
      @empty = false
      removed = @sources.keys - files
      removed.each { |file| @sources.delete(file); @results.delete(file) }
      checked = files.filter_map do |file|
        next if !force && @sources[file] && !@sources[file].changed?
        sources = @sources[file] ||= CheckSources.new
        @results[file] = inspect_entry(file, sources)
        file
      end
      return if checked.empty? && removed.empty?
      report(checked, @results.values_at(*files))
    end

    private

    def empty_suite
      return if @empty
      @empty = true
      @sources.clear
      @results.clear
      error = ArgumentError.new("no test or spec files found in #{@entry}")
      return report([], [failure(@entry, error, :input, @entry, nil)])
    end

    def report(checked, entries)
      {version: 1, stage: "ruby", ok: ok?, checked: checked, entries: entries}
    end

    def inspect_entry(file, sources)
      sources.refresh do
        sources.realpath(file)
        if @compile
          @compile.call(file, sources)
        else
          Commands.program(file, tests: @tests, plugins: @plugins, sources: sources)
        end
      end
      {entry: file, ok: true}
    rescue Unsupported => error
      failure(file, error, error.kind, error.path, error.line)
    rescue ArgumentError, SystemCallError, LoadError, JSON::ParserError => error
      failure(file, error, :input, file, nil)
    end

    def failure(file, error, kind, path, line)
      diagnostic = {kind: kind, path: path || file, line: line, message: error.message}
      diagnostic[:repair] = error.repair if error.is_a?(Unsupported) && error.repair
      {entry: file, ok: false, diagnostic: diagnostic}
    end
  end
end
