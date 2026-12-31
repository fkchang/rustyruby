# frozen_string_literal: true

require "digest"
require "fileutils"
require "json"
require "open3"
require "tmpdir"
require "timeout"

module FeedbackStudy
  ROOT = File.expand_path("../..", __dir__)
  CLI = [RbConfig.ruby, File.join(ROOT, "bin/rustyrb")].freeze
  ROUNDS = 5
  module_function

  def watch_edits(read)
    original = File.read("index/main.rb")
    broken = original.sub('callers = "".split(",")', "callers = [0]")
    Array.new(ROUNDS * 2) do |i|
      File.write("next.rb", i.even? ? broken : original)
      time do
        File.rename("next.rb", "index/main.rb")
        result = read.call
        raise result.inspect unless result.fetch("ok") == i.odd?
      end
    end
  end

  def write_threshold_test
    File.write("test/threshold_test.rb", <<~APP)
      require "minitest/autorun"
      require_relative "../threshold"
      class Threshold < Minitest::Test
        def test_boundary
          assert qualifies?(80)
          refute qualifies?(79)
        end
      end
    APP
  end

  def tick = Process.clock_gettime(Process::CLOCK_MONOTONIC)

  def time
    start = tick
    yield
    ((tick - start) * 1000).round(2)
  end

  def cli(args, error = nil)
    out, err, status = Open3.capture3(*CLI, *args)
    raise "#{args.inspect}: #{err}#{out}" unless error ? !status.success? && (out + err).include?(error) : status.success?
    out
  end

  def compare(commands, error = nil)
    results = commands.keys.to_h { |name| [name, []] }
    commands.each_value { |args| cli(args, error) }
    ROUNDS.times do |i|
      order = i.odd? ? commands.to_a.reverse : commands.to_a
      order.each do |name, args|
        results[name] << time { cli(args, error) }
      end
    end
    results
  end

  def check_build(entry, error = nil)
    compare({check: ["check", entry], emit: ["emit", entry],
             build: ["build", "--force", entry, "--out", "app"]}, error)
  end

  def watch
    Open3.popen3(*CLI, "check", "--json", "--watch", "index/main.rb") do |_, out, _, waiter|
      begin
        read = -> { JSON.parse(Timeout.timeout(8) { out.readline }) }
        raise "initial check" unless read.call.fetch("ok")
        watch_edits(read)
      ensure
        Process.kill("INT", waiter.pid) if waiter.alive?
        Process.kill("KILL", waiter.pid) unless waiter.join(3)
      end
    end
  end

  def suite
    FileUtils.mkdir_p(%w[test lib])
    FileUtils.cp(File.join(ROOT, "examples/team_strength_percentage/lib/team.rb"), "lib")
    FileUtils.cp(File.join(ROOT, "examples/team_strength_percentage/test/team_test.rb"), "test")
    FileUtils.cp(File.join(ROOT, "experiments/spec_workflow/rules.rb"), ".")
    FileUtils.cp(File.join(ROOT, "experiments/spec_workflow/test/rules_spec.rb"), "test")
    FileUtils.cp(File.join(ROOT, "examples/score_report/rules.rb"), "threshold.rb")
    write_threshold_test
    affected = %w[test --affected rules.rb test]
    raise "selection changed" unless cli(affected + ["--list"]).lines.map(&:chomp) == ["test/rules_spec.rb"]
    compare({all: %w[test test], affected: affected})
  end

  def capture
    FileUtils.cp_r(File.join(ROOT, "experiments/map_build/index"), ".")
    FileUtils.cp(File.join(ROOT, "examples/chat_canvas/hosted/match.rb"), ".")
    results = {index: check_build("index/main.rb"), matcher: check_build("match.rb"), watch_ms: watch}
    File.write("index/main.rb", File.read("index/main.rb").sub('callers = "".split(",")', "callers = [0]"))
    results[:incompatible_array] = check_build("index/main.rb", "include? expects an Array and matching element")
    File.write("match.rb", File.read("match.rb").sub("letters = word.chars", "letters = word[1, word.length - 1].chars"))
    results[:slice] = check_build("match.rb", "String slicing is unsupported")
    results[:suite] = suite
    results
  end
end

if $PROGRAM_NAME == __FILE__
  Dir.chdir(FeedbackStudy::ROOT) do
    paths = %w[bin/rustyrb experiments/fast_feedback/run.rb examples/chat_canvas/hosted/match.rb
      experiments/map_build/index/main.rb experiments/map_build/index/display.rb] + Dir["lib/rustyruby/**/*.rb"].sort
    report = {ruby: RUBY_DESCRIPTION, rust: `rustc --version`.strip,
              revision: `git rev-parse HEAD`.strip,
              source_sha256: Digest::SHA256.hexdigest(paths.map { |p| p + "\0" + File.binread(p) }.join),
              rounds: FeedbackStudy::ROUNDS}
    report[:ms] = Dir.mktmpdir("feedback") { |dir| Dir.chdir(dir) { FeedbackStudy.capture } }
    puts JSON.pretty_generate(report)
  end
end
