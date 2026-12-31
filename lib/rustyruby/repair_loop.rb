# frozen_string_literal: true

require "tempfile"
require_relative "check"
require_relative "repair"

module RustyRuby
  # Run the compiler against an in-memory edit sequence. Never accept
  # caller-supplied edits, file names or byte ranges from a tool request.
  class RepairLoop
    LIMIT = 8

    class Overlay < CheckSources
      attr_reader :changes

      def initialize
        super
        @changes = {}
      end

      def parse_file(path)
        bytes = changes[File.realpath(path)]
        bytes ? Prism.parse(bytes, filepath: path) : super
      end
    end

    def self.call(args)
      flags, files = args.partition { |arg| %w[--json --apply].include?(arg) }
      raise ArgumentError, Commands::HELP.fetch("repair") unless files.one? && !files.first.start_with?("-")
      result = new(files.first).run(apply: flags.include?("--apply"))
      puts(flags.include?("--json") ? JSON.generate(result) : format(result))
      exit 1 unless result[:ok]
    end

    def self.format(result)
      lines = result[:edits].map { |e| "#{e[:path]}:#{e[:line]} #{e[:original]} -> #{e[:replacement]}" }
      lines << "#{result[:applied].size} file(s) written. Run native checks." unless result[:applied].empty?
      lines << (result[:ok] ? "Ruby check passed (#{result[:status]})" : result[:message])
      lines.join("\n")
    end

    def initialize(entry)
      @entry = entry
      @root = File.realpath(File.dirname(entry))
      @overlay = Overlay.new
      @original = {}
      @edits = []
      @applied = []
    end

    def run(apply: false)
      failure = prepare
      return failure if failure
      return result(:clean) if @edits.empty?
      return result(:preview) unless apply
      raise ArgumentError, "Inputs changed during repair" if @overlay.changed?
      @original.each_key { |path| validate(path) }
      @overlay.changes.each { |path, bytes| publish(path, bytes) }
      result(:applied)
    rescue ArgumentError, SystemCallError => e
      result(:blocked, e.message)
    end

    private

    def prepare
      while (failure = diagnose)
        return result(:blocked, failure[:message]) unless failure[:repair]
        return result(:limit, "Repair limit reached (#{LIMIT})") if @edits.size >= LIMIT
        stage(failure)
      end
    end

    def result(status, message = nil)
      {ok: message.nil?, status: status, edits: @edits, applied: @applied, message: message}.compact
    end

    def diagnose
      check = Check.new(@entry) do |path, _|
        Commands.program(path, sources: @overlay)
      end
      check.poll[:entries].first[:diagnostic]
    end

    def target(path)
      real = File.realpath(path)
      unless real.start_with?(@root + File::SEPARATOR) && File.extname(real) == ".rb" &&
             !File.symlink?(path) && File.file?(real) && File.stat(real).nlink == 1
        raise ArgumentError, "Refusing linked or out-of-scope source: #{path}"
      end
      real
    end

    def stage(failure)
      edit = failure.fetch(:repair)
      path = target(failure.fetch(:path))
      initial = @original[path] ||= File.binread(path)
      bytes = @overlay.changes[path] ||= initial.dup
      span = edit[:start_byte]...edit[:end_byte]
      unless Digest::SHA256.hexdigest(bytes) == edit[:source_sha256] && bytes[span] == edit[:original].b
        raise ArgumentError, "Stale repair for #{path}"
      end
      bytes[span] = edit[:replacement].b
      @edits << edit.merge(path: failure[:path], line: failure[:line])
    end

    def validate(path)
      raise ArgumentError, "Source changed: #{path}" unless target(path) == path && File.binread(path) == @original.fetch(path)
    end

    def publish(path, bytes)
      Tempfile.create(".rustyrb-edit", File.dirname(path)) do |file|
        file.binmode
        file.write(bytes)
        file.chmod(File.stat(path).mode & 0777)
        file.close
        validate(path)
        File.rename(file.path, path)
        @applied << path
      end
    end
  end
end
