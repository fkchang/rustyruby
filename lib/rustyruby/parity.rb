# frozen_string_literal: true

require "json"
require "optparse"
require "tmpdir"

module RustyRuby
  # One independent, newline-terminated result per input row.
  class Parity
    DEFAULT_SEED = 4512
    DEFAULT_CASES = 512
    ERROR_PREVIEW_BYTES = 512
    MAX_CASES = 10_000
    MAX_BYTES = 4 * 1024 * 1024
    MAX_REDUCTIONS = 48
    TIMEOUT = 10
    EDGES = ["", "0", "-1", "9223372036854775807,-9223372036854775808"].freeze
    WORDS = %w[alpha École café 東京 Ruby ruby].freeze

    def self.call(argv)
      new.run(argv)
    rescue InvalidRun => error
      raise ArgumentError, error.message
    end

    def run(argv)
      parse(argv)
      rows = inputs
      Dir.mktmpdir("rustyruby-parity-") do |dir|
        @binary = File.join(dir,"native")
        Commands.build([@entry,"--out",@binary], quiet: true)
        report = compare(rows)
        puts(@json ? JSON.generate(report) : describe(report))
        exit 1 unless report[:ok]
      end
    end

    private

    def parse(argv)
      @seed, @count, @generator = DEFAULT_SEED, DEFAULT_CASES, "integers"
      explicit = argv.any? { |arg| %w[--seed --cases --generator].include?(arg.split("=",2).first) }
      OptionParser.new do |opts|
        opts.require_exact = true
        opts.on("--seed N", Integer) { |n| @seed = n }
        opts.on("--cases N", Integer) { |n| @count = n }
        opts.on("--generator NAME", %w[integers words]) { |name| @generator = name }
        opts.on("--input FILE") { |file| @input = file }
        opts.on("--oracle FILE") { |file| @oracle = file }
        opts.on("--json") { @json = true }
      end.parse!(argv)
      raise ArgumentError, "--input replaces generation options" if @input && explicit
      raise ArgumentError, Commands::HELP.fetch("parity") unless argv.one?
      @entry = File.realpath(argv.first)
      @oracle = File.realpath(@oracle || @entry)
    end

    def inputs
      return read_rows if @input
      raise ArgumentError, "cases must be 1..#{MAX_CASES}" unless (1..MAX_CASES).cover?(@count)
      random = Random.new(@seed)
      Array.new(@count) do |i|
        if @generator == "integers"
          EDGES[i] || Array.new(random.rand(0..40)) { random.rand(-12..12) }.join(",")
        else
          Array.new(random.rand(0..20)) { WORDS.sample(random: random) }.join(" ")
        end
      end
    end

    def read_rows
      data = File.binread(@input, MAX_BYTES + 1).to_s.force_encoding("UTF-8")
      raise ArgumentError, "expected nonempty UTF-8 input up to #{MAX_BYTES} bytes" unless !data.empty? && data.valid_encoding? && data.bytesize <= MAX_BYTES
      rows = data.lines.map(&:chomp)
      raise ArgumentError, "at most #{MAX_CASES} input rows" if rows.size > MAX_CASES
      rows
    end

    def compare(rows)
      details = @input ? {input: @input} : {seed: @seed, generator: @generator}
      reference, native = evaluate(rows)
      index = rows.each_index.find { |i| reference[i] != native[i] }
      report = {version: 1, cases: rows.size, ok: !index, **details}
      return report unless index
      report.merge(row: index + 1, original: rows[index], cruby: reference[index], native: native[index],
                   reduced: shrink(rows[index]))
    end

    # Only claim a reduction if it still fails in isolation. Reject candidates
    # that become invalid inputs rather than confusing a crash with a mismatch.
    def shrink(row)
      @probes = 0
      return unless mismatch?(row)
      separator = @input ? "" : @generator == "integers" ? "," : " "
      parts = row.split(separator, -1)
      parts = reduce(parts, separator)
      zeros = Array.new(parts.size,"0").join(separator)
      candidate = separator == "," && mismatch?(zeros) ? zeros : parts.join(separator)
      reference, native = evaluate([candidate])
      {input: candidate, cruby: reference.first, native: native.first} if reference != native
    end

    def reduce(parts, separator)
      width = [parts.size / 2, 1].max
      while width.positive? && @probes < MAX_REDUCTIONS
        offset = 0
        while offset < parts.size && @probes < MAX_REDUCTIONS
          candidate = parts.dup
          candidate.slice!(offset, width)
          if mismatch?(candidate.join(separator))
            parts = candidate
          else
            offset += width
          end
        end
        width /= 2
      end
      parts
    end

    class InvalidRun < StandardError; end

    def mismatch?(row)
      return false if @probes >= MAX_REDUCTIONS
      @probes += 1
      reference, native = evaluate([row])
      reference != native
    rescue InvalidRun
      false
    end

    def evaluate(rows)
      data = rows.join("\n") + "\n"
      [[RbConfig.ruby, "-EUTF-8", @oracle], [@binary]].map do |command|
        out = execute(command, data)
        lines = out.lines
        unless out.valid_encoding? && out.end_with?("\n") && lines.size == rows.size
          raise InvalidRun, "expected #{rows.size} UTF-8 lines, received #{lines.size} from #{command.last}"
        end
        lines
      end
    end

    def execute(command, data)
      Dir.mktmpdir("parity-input-") do |dir|
        File.binwrite(File.join(dir,"in"),data)
        captured = %w[in out err].map { |name| File.join(dir,name) }
        status = launch(command,dir,*captured)
        err = File.binread(captured.last, ERROR_PREVIEW_BYTES).to_s
        raise InvalidRun, "#{command.last} failed: #{err.force_encoding("UTF-8").scrub}" unless status.success? && err.empty?
        out = File.binread(captured[1], MAX_BYTES + 1).to_s.force_encoding("UTF-8")
        raise InvalidRun, "output exceeds #{MAX_BYTES} bytes" if out.bytesize > MAX_BYTES
        out
      end
    end

    def launch(command, dir, input, output, error)
      pid = Process.spawn([command.first, command.first], *command.drop(1), chdir: dir, in: input, out: output, err: error, pgroup: true)
      waiter = Process.detach(pid)
      return waiter.value if waiter.join(TIMEOUT)
      begin
        Process.kill("KILL", -pid)
      rescue Errno::ESRCH
        # The process may have exited just after the deadline.
      end
      waiter.join
      raise InvalidRun, "timed out after #{TIMEOUT}s"
    end

    def describe(report)
      label = @input || "#{@generator} seed #{@seed}"
      return "CRuby and native matched on #{report[:cases]} rows (#{label})." if report[:ok]
      ["Mismatch on row #{report[:row]} (#{label}): #{report[:original].inspect}",
       "CRuby #{report[:cruby].inspect}, native #{report[:native].inspect}",
       report[:reduced] ? "Reproduces with #{report[:reduced][:input].inspect}" : "Replay the original batch."].join("\n")
    end
  end
end
