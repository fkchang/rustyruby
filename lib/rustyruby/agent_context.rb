# frozen_string_literal: true

require_relative "catalog"
require_relative "method_map"

module RustyRuby
  # Rank explicit API references first, then specific language operations.
  # Rules read only the request. An unrelated task receives no catalog text.
  module AgentContext
    PREFIX = <<~TEXT.freeze
      Implement the requested change in the local RustyRuby application.
      Inspect relevant source together, use supported Ruby idioms, preserve existing behavior outside the request, and verify the change.
      Method locations are relative to the entry directory. The compiler map covers resolved calls only.
    TEXT
    RULES = {
      "String#downcase" => /\b(?:case[- ]insensitive|ignore case|lowercas(?:e|ing)|downcase)\b/i,
      "String#[]" => /\b(?:leading (?:minus|dash)|substring|string slic\w*|strip (?:a |the )?prefix)\b/i,
      "Hash#[]" => /\b(?:lookup by|group by|per[- ]key|(?:highest|lowest|best|largest|smallest)\b.{0,32}\b(?:per|for each)|each\b.{0,30}\b(?:highest|lowest|best))\b/i,
      "Array#include?" => /\b(?:dedup\w*|unique|distinct|membership|ignore (?:repeated|duplicate)|count each\b.{0,32}\bonce)\b/i,
      "Hash#fetch" => /\b(?:missing key|fallback value|fetch with default)\b/i,
      "Array#last" => /\blast (?:element|item)\b/i,
      "Array#first" => /\bfirst (?:element|item)\b/i
    }.freeze

    module_function

    def select(request)
      explicit = request.scan(/\b[A-Z]\w*#(?:\[\]=?|<<|\w+[!?]?)/).select { |id| Catalog::DETAILS.key?(id) }
      inferred = RULES.filter_map { |id, pattern| id if request.match?(pattern) }
      (explicit + inferred).uniq.take(2)
    end

    def render(request, entry:, map:, focus: nil, workflow: nil)
      raise ArgumentError, "provide a nonempty task on stdin" if request.strip.empty?
      parts = [PREFIX.rstrip, workflow, "Entry: #{entry}", ("Focus: #{focus}" if focus), request.strip, map.strip]
      select(request).each do |id|
        signature, limits = Catalog::DETAILS.fetch(id)
        parts << [id, signature, limits].compact.join(" ")
      end
      parts.compact.reject(&:empty?).join("\n") + "\n"
    end

    def call(arguments)
      focus = nil
      if arguments.first == "--focus"
        arguments.shift
        focus = arguments.shift
        raise ArgumentError, Commands::HELP.fetch("context") if !focus || focus.start_with?("-")
      end
      raise ArgumentError, Commands::HELP.fetch("context") unless arguments.one? && !arguments.first.start_with?("-")
      entry = arguments.first
      map = MethodMap.new(entry, compact: true, focus: focus)
      Commands.program(entry, method_map: map)
      print render($stdin.read, entry: entry, map: map.to_s, focus: focus)
    end
  end
end
