# frozen_string_literal: true

require "pathname"
require "set"

module RustyRuby
  # Compiler identities are symbols for helpers and [owner, name] for instance methods.
  class MethodMap
    ENTRY = "<entry>"
    COVERAGE = "Direct helper and instance calls resolved during lowering. Uncompiled bodies have no inferred links."

    def initialize(entry, compact: false, focus: nil, effects: nil, directional: false)
      @directional = directional
      @effects = effects
      @keys = {}
      @compact = compact
      @focus = focus
      @entry = Pathname(entry).realpath
      @definitions = {}
      @signatures = Hash.new { |hash, key| hash[key] = Set.new }
      @callers = Hash.new { |hash, key| hash[key] = Set.new }
      @callees = Hash.new { |hash, key| hash[key] = Set.new }
    end

    def define(key, location)
      path, line = location
      file = Pathname(path).realpath.relative_path_from(@entry.dirname)
      @keys[id(key)] = key if @effects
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

    def report(focus: @focus, compact: @compact)
      names = selected_names(focus)
      data = {version: 1, entry: @entry.basename.to_s}
      data[:focus] = focus if focus
      if compact
        data[:compact] = true
      else
        data[:coverage] = focus ? "#{COVERAGE} Only links inside the selected neighborhood are shown." : COVERAGE
        data[:callees] = (@callees[ENTRY] & names).sort
      end
      data[:methods] = names.sort.map { |name| row(name, names, compact) }
      data
    end

    def to_s(focus: @focus, compact: @compact)
      data = report(focus: focus, compact: compact)
      if compact
        return data[:methods].map do |r|
          prefix = CLIOutput.direction(r[:id], focus, @callers[focus], @callees[focus]) if @directional
          "#{prefix}#{r[:id]} #{r[:file]}:#{r[:line]}#{effect_label(r)}"
        end.join("\n")
      end
      lines = [data[:coverage], "#{ENTRY} #{data[:entry]} calls: #{list(data[:callees])}"]
      data[:methods].each do |row|
        signatures = row[:signatures].empty? ? "unknown" : row[:signatures].join(" | ")
        lines << "#{row[:id]} #{signatures}  #{row[:file]}:#{row[:line]}#{effect_label(row)}"
        lines << "  callers: #{list(row[:callers])}  callees: #{list(row[:callees])}"
      end
      lines.join("\n")
    end

    private

    def selected_names(focus)
      return @definitions.keys.to_set unless focus
      raise ArgumentError, "unknown method #{focus.inspect} (use the exact map ID)" unless @definitions.key?(focus)
      (@callers[focus] | @callees[focus]).add(focus).delete(ENTRY)
    end

    def row(name, names, compact)
      result = {id: name, **@definitions.fetch(name)}
      result[:effects] = @effects.methods.fetch(@keys.fetch(name), [:unknown]) if @effects
      return result if compact
      result[:signatures] = @signatures[name].sort
      result[:callers] = @callers[name].select { |id| id == ENTRY || names.include?(id) }.sort
      result[:callees] = (@callees[name] & names).sort
      result
    end

    def effect_label(row)
      return "" unless @effects
      " [#{row[:effects].empty? ? 'pure' : row[:effects].join(', ')}]"
    end

    def id(key)
      key.is_a?(Array) ? key.join("#") : key.to_s
    end

    def list(names)
      names.empty? ? "-" : names.join(", ")
    end
  end
end
