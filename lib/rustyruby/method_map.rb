# frozen_string_literal: true

require "pathname"
require "set"

module RustyRuby
  # Compiler identities are symbols for helpers and [owner, name] for instance methods.
  class MethodMap
    ENTRY = "<entry>"
    COVERAGE = "Direct helper and instance calls resolved during lowering. Uncompiled bodies have no inferred links."

    def initialize(entry)
      @entry = Pathname(entry).realpath
      @definitions = {}
      @signatures = Hash.new { |hash, key| hash[key] = Set.new }
      @callers = Hash.new { |hash, key| hash[key] = Set.new }
      @callees = Hash.new { |hash, key| hash[key] = Set.new }
    end

    def define(key, location)
      path, line = location
      file = Pathname(path).realpath.relative_path_from(@entry.dirname)
      @definitions[id(key)] = {file: file.to_s, line: line}
    end

    def signature(key, arguments, result)
      @signatures[id(key)] << "(#{arguments.join(', ')}) -> #{result}"
    end

    def link(caller, callee)
      from = caller ? id(caller) : ENTRY
      to = id(callee)
      @callees[from] << to
      @callers[to] << from
    end

    def report
      methods = @definitions.keys.sort.map do |name|
        {id: name, **@definitions.fetch(name), signatures: @signatures[name].sort,
          callers: @callers[name].sort, callees: @callees[name].sort}
      end
      {version: 1, entry: @entry.basename.to_s, coverage: COVERAGE, callees: @callees[ENTRY].sort, methods: methods}
    end

    def to_s
      data = report
      lines = [COVERAGE, "#{ENTRY} #{data[:entry]} calls: #{list(data[:callees])}"]
      data[:methods].each do |row|
        signatures = row[:signatures].empty? ? "unknown" : row[:signatures].join(" | ")
        lines << "#{row[:id]} #{signatures}  #{row[:file]}:#{row[:line]}"
        lines << "  callers: #{list(row[:callers])}  callees: #{list(row[:callees])}"
      end
      lines.join("\n")
    end

    private

    def id(key)
      key.is_a?(Array) ? key.join("#") : key.to_s
    end

    def list(names)
      names.empty? ? "-" : names.join(", ")
    end
  end
end
