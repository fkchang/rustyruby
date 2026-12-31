# frozen_string_literal: true

require_relative "check"
require_relative "effects"
require_relative "agent_context"

module RustyRuby
  # Keep compile-time extension output off both JSON protocols.
  module CompilerStdio
    def self.run(server)
      protocol = $stdout.dup
      $stdout.reopen($stderr)
      $stdin.each_line do |line|
        reply = server.respond(line)
        next unless reply
        protocol.puts JSON.generate(reply)
        protocol.flush
        break if reply[:shutdown]
      end
    ensure
      $stdout.reopen(protocol)
      protocol.close
    end
  end

  # One trusted entry per process. All operations are serial and read-only.
  class CompilerService
    def self.call(arguments)
      raise ArgumentError, Commands::HELP.fetch("serve") unless arguments.one? && !arguments.first.start_with?("-")
      CompilerStdio.run(new(arguments.first))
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
      when "reset" then reset_session(id)
      when "catalog" then {id: id, ok: true, result: Catalog.lookup(string(request, "query"))}
      when "check", "map", "context" then inspect_source(id, request)
      else raise ArgumentError, "unknown operation"
      end
    rescue JSON::ParserError, ArgumentError => error
      {id: id, ok: false, error: error.message}
    end

    private

    def reset_session(id)
      reset
      {id: id, ok: true}
    end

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

      reply.merge(result: navigation(request))
    end

    def string(request, key)
      value = request[key]
      raise ArgumentError, "expected a string for #{key}" unless value.is_a?(String)
      value
    end

    def navigation(request)
      focus = string(request, "focus") if request.key?("focus")
      if request["op"] == "map"
        compact = request.fetch("compact", false)
        raise ArgumentError, "expected boolean compact" unless [true, false].include?(compact)
        @map.report(focus: focus, compact: compact)
      else
        AgentContext.render(string(request, "task"), entry: @entry, focus: focus, map: @map.to_s(focus: focus, compact: true))
      end
    end
  end
end
