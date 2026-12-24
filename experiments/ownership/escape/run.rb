# frozen_string_literal: true

require_relative "../../../examples/chat_canvas/scale/matcher/run"
require_relative "compiler"

module EscapeStudy
  class Runner
    include MatcherStudy
    MODES = %w[stock local full].freeze
    HELPER = File.join(__dir__, "helper.rb")
    PAYLOAD_BYTES = 4096
    SEARCH_BATCHES = 25
    MEMORY_ROUNDS = 6

    def initialize(mode)
      @mode = mode
    end

    def environment
      files = %w[analysis.rb compiler.rb run.rb].map { |name| File.binread(File.join(__dir__, name)) }
      super.merge("mode" => @mode, "experiment_sha256" => digest(files.join))
    end

    def build(source, binary)
      return super if @mode == "stock"
      compiler = Compiler.new(source, interprocedural: @mode == "full")
      program = compiler.compile
      RustyRuby::Commands.compile_native(program, source, binary, release: true)
      rust = program.source.gsub(source, SOURCE)
      { "source_sha256" => digest(File.binread(source)), "rust_sha256" => digest(rust),
        "binary_bytes" => File.size(binary), "clone_sites" => rust.scan(".clone()").size,
        "to_string_sites" => rust.scan(".to_string()").size, "decisions" => compiler.decisions }
    end

    def revisit
      baseline = JSON.parse(File.read(BASELINE))
      report = Dir.mktmpdir("escape-revisit") { |dir| capture(dir) }
      compare(report, baseline)
      report
    end

    def extended_inputs
      workloads.merge("mixed" => parity_cases,
        "many_fuzzy" => search("rpt vrfy") * SEARCH_BATCHES,
        "many_exact" => search("report studio") * SEARCH_BATCHES,
        "many_long_exact" => search("report", width: FIELD_LIMIT) * SEARCH_BATCHES)
    end

    def peak_rss(bins, input)
      return unless RUBY_PLATFORM.include?("darwin")
      samples = bins.transform_values { [] }
      MEMORY_ROUNDS.times do |round|
        bins.keys.rotate(round).each do |mode|
          _, stats, status = Open3.capture3("/usr/bin/time", "-l", bins[mode], stdin_data: input)
          abort stats unless status.success?
          samples[mode] << Integer(stats[/([0-9]+)\s+maximum resident set size/, 1])
        end
      end
      samples
    end

    def benchmark
      Dir.mktmpdir("escape-paired") do |dir|
        matcher = paired(dir, File.join(ROOT, SOURCE), extended_inputs)
        helper = paired(dir, HELPER, "read_only" => "order:".ljust(PAYLOAD_BYTES, "x"))
        { "environment" => environment, "matcher" => matcher, "helper" => helper }
      end
    end

    def paired(dir, source, inputs)
      bins = MODES.to_h { |mode| [mode, File.join(dir, "#{File.basename(source)}-#{mode}")] }
      builds = bins.to_h { |mode, path| [mode, Runner.new(mode).build(source, path)] }
      rows = inputs.to_h do |name, input|
        expected = run(RbConfig.ruby, source, input: input)
        bins.each_value { |binary| elapsed(binary, input, expected) }
        row = measure(input, bins, expected)
        puts "%-20s %9.3f %9.3f %9.3f" % [name, *MODES.map { |mode| median_ms(row, mode) }]
        [name, row]
      end
      name = inputs.key?("batch_unique") ? "batch_unique" : inputs.keys.first
      { "builds" => builds, "workloads" => rows, "rss_workload" => name, "peak_rss_bytes" => peak_rss(bins, inputs.fetch(name)) }
    end
  end
end

if $PROGRAM_NAME == __FILE__
  abort "Usage: ruby #{$PROGRAM_NAME} NEW_DIRECTORY" unless ARGV.one?
  Dir.mkdir(ARGV.first)
  study = EscapeStudy::Runner.new("full")
  revisit = study.revisit
  puts "Paired medians (ms)     stock     local      full"
  paired = study.benchmark
  { "revisit" => revisit, "paired" => paired }.each do |name, data|
    File.write(File.join(ARGV.first, "#{name}.json"), JSON.pretty_generate(data) + "\n", mode: "wx")
  end
end
