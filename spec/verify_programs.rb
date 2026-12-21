require "open3"
require "tmpdir"
require "rbconfig"

module ProgramChecks
  ROOT = File.expand_path("..", __dir__)
  CLI = [RbConfig.ruby, File.join(ROOT, "bin/rustyrb")]

  def self.capture(*args)
    out, err, status = Open3.capture3(*args)
    [out, err, status.exitstatus]
  end

  def self.check_parity(source, binary, inputs)
    inputs.each do |argv|
      expected = capture(RbConfig.ruby, source, *argv)
      actual = capture(binary, *argv)
      next if expected == actual
      abort "#{source} #{argv.inspect}\nCRuby: #{expected.inspect}\nRust:  #{actual.inspect}"
    end
  end

  def self.build(source, binary)
    out, err, status = capture(*CLI, "build", "--release", source, "--out", binary)
    abort "build failed for #{source}: #{out}#{err}" unless status == 0 && File.executable?(binary)
  end

  def self.verify
    scores = "examples/programs/scores.rb"
    corpus = {
      "examples/programs/ruby_job.rb" => [[]],
      "examples/programs/hello.rb" => [[], ["unused"]],
      "examples/programs/numbers.rb" => [[], %w[0 -2 +3], %w[0xff 0b10 0o10 1_000], [" 42 "], ["1", "oops"], ['#{bad}']],
      scores => [[], %w[72 91 85], %w[79 80], %w[1 2], ["oops"], ["99", "oops"], ["--release"],
                 ["-9223372036854775808", "9223372036854775807"]]
    }
    Dir.mktmpdir do |dir|
      corpus.each do |source, inputs|
        binary = File.join(dir, File.basename(source, ".rb"))
        build(source, binary)
        check_parity(source, binary, inputs)
      end

      score_binary = File.join(dir, "scores")
      out, err, status = capture(score_binary, "9223372036854775808")
      abort "missing i64 range diagnostic" unless status == 1 && out.empty? && err.include?("outside i64")

      [%w[72 91 85], ["--out"]].each do |argv|
        abort "run did not forward arguments or exit status" unless
          capture(*CLI, "run", scores, "--", *argv) == capture(RbConfig.ruby, scores, *argv)
      end
      text, err, status = capture(*CLI, "explain", "#{scores}:2")
      abort "missing find explanation: #{text}#{err}" unless
        status == 0 && text.include?("values.find") && text.include?(".iter()") &&
        text.include?("Option<i64>") && text.match?(/borrow/i)

      require_relative "../lib/rustyruby/program"
      generated = RustyRuby::Program.new(scores).compile
      emitted, err, status = capture(*CLI, "emit", scores)
      abort "emit disagrees with compiled source: #{err}" unless status == 0 && emitted == generated.source
      rust_line = generated.source.lines.index { |line| line.include?(".copied().find(") }
      abort "missing reverse source mapping" unless rust_line && generated.ruby_line_for(rust_line + 1) == 2

      variant = File.join(dir, "changed.rb")
      source = File.read(scores).gsub("first_at_least", "first_below").gsub("minimum", "ceiling")
      File.write(variant, source.sub("value >= ceiling", "value < ceiling").sub("scores, 80", "scores, 25"))
      binary = File.join(dir, "changed")
      build(variant, binary)
      check_parity(variant, binary, [%w[30 20 10], %w[80 99]])

      File.write(variant, source.sub("value >= ceiling", "value.send(:positive?)"))
      failed_target = File.join(dir, "invalid-output")
      _, err, status = capture(*CLI, "build", variant, "--out", failed_target)
      abort "unsupported predicate did not fail at its Ruby line: #{err}" unless
        status != 0 && err.include?("#{variant}:2") && !File.exist?(failed_target)
    end
    puts "Four native programs and a source variant matched CRuby stdout, stderr and status. CLI run and explain passed."
  end
end

Dir.chdir(ProgramChecks::ROOT) { ProgramChecks.verify }
