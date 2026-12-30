# frozen_string_literal: true

require_relative "../examples/chat_canvas/scale/matcher/run"

module MatcherParity
  module_function

  def compare(input, expected, actual, seed, row)
    lines = input.lines
    ruby = expected.lines
    native = actual.lines
    index = (0...[lines.size, ruby.size, native.size].max).find do |i|
      !lines[i] || !ruby[i] || ruby[i] != native[i]
    end
    return unless index

    number = row || index + 1
    replay = "MATCH_SEED=#{seed} ruby spec/verify_matcher_parity.rb"
    replay = "MATCH_ROW=#{number} #{replay}" if lines[index]
    raise "Matcher mismatch at row #{number}, input #{lines[index].inspect}, " \
      "CRuby #{ruby[index].inspect}, native #{native[index].inspect}\nReplay: #{replay}"
  end

  def verify
    seed = Integer(ENV.fetch("MATCH_SEED", MatcherStudy::SEED))
    row = Integer(ENV["MATCH_ROW"]) if ENV.key?("MATCH_ROW")
    input = MatcherStudy.parity_cases(seed: seed)
    if row
      raise ArgumentError, "MATCH_ROW is one-based" unless row.positive?
      input = input.lines.fetch(row - 1)
    end
    Dir.mktmpdir("matcher-parity") do |dir|
      binary = File.join(dir, "matcher")
      MatcherStudy.run(*MatcherStudy::CLI, "build", MatcherStudy::SOURCE, "--out", binary)
      expected = MatcherStudy.run(RbConfig.ruby, "-EUTF-8", MatcherStudy::SOURCE, input: input)
      actual = MatcherStudy.run(binary, input: input)
      compare(input, expected, actual, seed, row)
      puts "Red Leader seed #{seed} passed: #{MatcherStudy.fingerprints(input, actual)}"
    end
  end
end

MatcherParity.verify
