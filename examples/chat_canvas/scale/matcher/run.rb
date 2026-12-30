# frozen_string_literal: true

require "digest"
require "json"
require "open3"
require "rbconfig"
require "time"
require "tmpdir"

module MatcherStudy
  ROOT = File.expand_path("../../../..", __dir__)
  SOURCE = "examples/chat_canvas/hosted/match.rb"
  ORIGINAL = "b1a64e82c28f9a56bf9cb9aee4a4db3a7e3dcd47"
  CLI = [RbConfig.ruby, "bin/rustyrb"].freeze
  SEED = 4512
  ROUNDS = 12
  TOPIC_LIMIT = 80
  FIELD_LIMIT = 4096
  SEARCH_ROWS = 80
  BATCH = 250
  BASELINE = File.join(__dir__, "baseline.json")
  module_function

  def run(*command, input: "")
    out, err, status = Open3.capture3(*command, stdin_data: input, chdir: ROOT)
    abort "#{command.first} failed: #{err}" unless status.success?
    abort "#{command.first} unexpected stderr: #{err}" unless err.empty?
    out
  end

  def topic(size, vocabulary)
    words = Array.new(size) { |i| "term#{i % vocabulary}" }
    "\t#{words.join(' ')}\n"
  end

  def search(query, width: 0)
    Array.new(SEARCH_ROWS) do |i|
      field = "report #{i} studio verify orchard changes".ljust(width, " abc")
      "#{query}\t#{field}\n"
    end.join
  end

  def workloads
    unique = topic(TOPIC_LIMIT, TOPIC_LIMIT)
    repeated = topic(TOPIC_LIMIT, 10)
    { "topics_short" => topic(8, 8), "topics_unique" => unique, "topics_repeated" => repeated,
      "batch_short" => topic(8, 8) * BATCH, "batch_unique" => unique * BATCH,
      "batch_repeated" => repeated * BATCH, "search_exact" => search("report studio"),
      "search_fuzzy" => search("rpt vrfy"), "search_miss" => search("zzz rpt vrfy"),
      "search_long_miss" => search("zzz rpt vrfy", width: FIELD_LIMIT) }
  end

  def parity_cases(seed: SEED)
    random = Random.new(seed)
    tokens = Array.new(40) { |i| "word#{i}" } + %w[茶 café naïve]
    examples = ["\t", "\tred blue green red blue white", "人工\t人工知能", "fr ch\tfirst chart",
                "zz\t", "zzz rpt\treport", "茶\t抹茶", "a b\tab", "rpt\treport"]
    BATCH.times do
      field = Array.new(random.rand(1..TOPIC_LIMIT)) { tokens.sample(random: random) }
      examples << "\t#{field.join(' ')}"
      examples << "#{field.first} #{tokens.sample(random: random)}\t#{field.join(' ')}"
    end
    examples.join("\n") + "\n"
  end

  def digest(text)
    Digest::SHA256.hexdigest(text)
  end

  def environment
    files = ["bin/rustyrb", *Dir.glob("lib/rustyruby/**/*.rb", base: ROOT)]
    compiler = files.map { |file| digest(File.binread(File.join(ROOT, file))) }.join
    { "utc" => Time.now.utc.iso8601, "checkout" => run("git", "rev-parse", "HEAD").strip,
      "compiler_sha256" => digest(compiler), "harness_sha256" => digest(File.binread(__FILE__)),
      "ruby" => RUBY_DESCRIPTION, "rustyrb" => run(*CLI, "--version").strip,
      "rustc" => run("rustc", "-Vv").strip, "platform" => run("uname", "-smr").strip,
      "cpu" => RUBY_PLATFORM.include?("darwin") ? run("sysctl", "-n", "machdep.cpu.brand_string").strip : nil,
      "build" => "rustyrb build --release", "original" => ORIGINAL, "seed" => SEED, "rounds" => ROUNDS }
  end

  def build(source, binary)
    rust = run(*CLI, "emit", source).gsub(source, SOURCE)
    run(*CLI, "build", "--release", source, "--out", binary)
    { "source_sha256" => digest(File.binread(source)), "rust_sha256" => digest(rust),
      "binary_bytes" => File.size(binary), "clone_sites" => rust.scan(".clone()").size,
      "to_string_sites" => rust.scan(".to_string()").size }
  end

  def verify(input, sources, binaries)
    expected = run(RbConfig.ruby, sources.fetch("original"), input: input)
    abort "missing reference rows" unless expected.lines.size == input.lines.size
    abort "Ruby behavior changed" unless run(RbConfig.ruby, sources.fetch("current"), input: input) == expected
    binaries.each do |name, binary|
      abort "#{name} differs from CRuby" unless run(binary, input: input) == expected
    end
    expected
  end

  def elapsed(binary, input, expected)
    start = Process.clock_gettime(Process::CLOCK_MONOTONIC, :nanosecond)
    output = run(binary, input: input)
    duration = Process.clock_gettime(Process::CLOCK_MONOTONIC, :nanosecond) - start
    abort "output changed during timing" unless output == expected
    duration
  end

  def measure(input, binaries, expected)
    samples = binaries.transform_values { [] }
    ROUNDS.times do |round|
      binaries.keys.rotate(round).each do |name|
        samples[name] << elapsed(binaries.fetch(name), input, expected)
      end
    end
    fingerprints(input, expected).merge("samples_ns" => samples)
  end

  def capture(dir)
    files = { "original" => File.join(dir, "match.rb"), "current" => File.join(ROOT, SOURCE) }
    File.write(files["original"], run("git", "show", "#{ORIGINAL}:#{SOURCE}"))
    binaries = files.to_h { |name, _| [name, File.join(dir, name)] }
    builds = files.to_h { |name, path| [name, build(path, binaries.fetch(name))] }
    inputs = workloads.merge("parity" => parity_cases)
    outputs = inputs.transform_values { |input| verify(input, files, binaries) }
    parity = fingerprints(inputs.delete("parity"), outputs.fetch("parity"))
    timings = inputs.to_h { |name, input| [name, measure(input, binaries, outputs.fetch(name))] }
    { "environment" => environment, "builds" => builds, "parity" => parity, "workloads" => timings }
  end

  def fingerprints(input, output)
    { "rows" => input.lines.size, "input_sha256" => digest(input), "output_sha256" => digest(output) }
  end

  def median_ms(row, variant)
    times = row.fetch("samples_ns").fetch(variant).sort
    (times[(times.size - 1) / 2] + times[times.size / 2]) / 2_000_000.0
  end

  def check_baseline(report, prior)
    abort "parity fixture or behavior drift" unless prior.fetch("parity") == report.fetch("parity")
    abort "workload list changed" unless prior.fetch("workloads").keys.sort == report.fetch("workloads").keys.sort
    report.fetch("workloads").each do |name, row|
      old = prior.fetch("workloads").fetch(name)
      abort "fixture or behavior drift: #{name}" unless old.except("samples_ns") == row.except("samples_ns")
    end
    keys = %w[platform cpu ruby rustc build rounds harness_sha256]
    changed = keys.reject { |key| prior["environment"][key] == report["environment"][key] }
    warn "Historical timings have different #{changed.join(', ')}" unless changed.empty?
  end

  def previous_ms(prior, report, name, variant)
    return "-" unless prior
    previous = prior.fetch("builds").fetch(variant)
    return "changed" unless previous.fetch("source_sha256") == report["builds"][variant]["source_sha256"]
    format("%.3f", median_ms(prior.fetch("workloads").fetch(name), variant))
  end

  def compare(report, prior)
    check_baseline(report, prior) if prior
    puts "Median ms per process     original   current    prior original    prior current"
    report.fetch("workloads").each do |name, row|
      printf "%-23s %9.3f %9.3f %17s %16s\n", name, median_ms(row, "original"), median_ms(row, "current"),
        previous_ms(prior, report, name, "original"), previous_ms(prior, report, name, "current")
    end
  end
end

if $PROGRAM_NAME == __FILE__
  abort "Usage: ruby #{$PROGRAM_NAME} NEW_REPORT.json" unless ARGV.one?
  abort "Choose a new report path" if File.exist?(ARGV.first)
  prior = JSON.parse(File.read(MatcherStudy::BASELINE)) if File.file?(MatcherStudy::BASELINE)
  report = Dir.mktmpdir("matcher-study") { |dir| MatcherStudy.capture(dir) }
  MatcherStudy.compare(report, prior)
  File.open(ARGV.first, "wx") { |file| file.puts JSON.pretty_generate(report) }
end
