# frozen_string_literal: true

require_relative "check"
require_relative "effects"
require_relative "agent_context"

module RustyRuby
  # One trusted entry per process. All operations are serial and read-only.
  class CompilerService
    def self.call(arguments)
      raise ArgumentError, Commands::HELP.fetch("serve") unless arguments.one? && !arguments.first.start_with?("-")
      service = new(arguments.first)
      # Keep output from trusted compile-time extensions off the protocol.
      protocol = $stdout.dup
      begin
        $stdout.reopen($stderr)
        $stdin.each_line do |line|
          reply = service.respond(line)
          protocol.puts JSON.generate(reply)
          protocol.flush
          break if reply[:shutdown]
        end
      ensure
        $stdout.reopen(protocol)
        protocol.close
      end
    end

    def initialize(entry)
      @entry = entry
      reset
    end

    def respond(line)
      request = JSON.parse(line)
      raise ArgumentError, "expected a JSON object" unless request.is_a?(Hash)
      id = request["id"]
      case request["op"]
      when "shutdown" then {id: id, ok: true, shutdown: true}
      when "reset"
        reset
        {id: id, ok: true}
      when "catalog"
        query = request["query"]
        raise ArgumentError, "expected a catalog name" unless query.is_a?(String)
        {id: id, ok: true, result: Catalog.lookup(query)}
      when "check", "map", "context" then inspect_source(id, request)
      else raise ArgumentError, "unknown operation"
      end
    rescue JSON::ParserError, ArgumentError => error
      {id: id, ok: false, error: error.message}
    end

    private

    def reset
      @snapshot = @map = @sources = nil
      @check = Check.new(@entry) do |file, sources|
        @sources = sources
        effects = Effects.new
        map = MethodMap.new(file, effects: effects)
        Commands.program(file, sources: sources, method_map: map, effects: effects)
        @map = map
      end
    end

    def inspect_source(id, request)
      update = @check.poll(force: @sources&.external)
      @snapshot = update if update
      reply = {id: id, ok: @snapshot[:ok], reused: update.nil?}
      unless @snapshot[:ok]
        @map = nil
        return reply.merge(diagnostic: @snapshot[:entries].first.fetch(:diagnostic))
      end
      return reply if request["op"] == "check"

      focus = request["focus"]
      raise ArgumentError, "expected a method ID" unless focus.nil? || focus.is_a?(String)
      if request["op"] == "map"
        compact = request.fetch("compact", false)
        raise ArgumentError, "expected boolean compact" unless [true, false].include?(compact)
        reply.merge(result: @map.report(focus: focus, compact: compact))
      else
        task = request["task"]
        raise ArgumentError, "expected a task string" unless task.is_a?(String)
        prompt = AgentContext.render(task, entry: @entry, focus: focus, map: @map.to_s(focus: focus, compact: true))
        reply.merge(result: prompt)
      end
    end
  end
end
