# frozen_string_literal: true

require_relative "compiler_service"
require_relative "repair_loop"

module RustyRuby
  # Local stdio only. The operator fixes the entry and write access at launch.
  class MCPServer
    VERSIONS = %w[2025-11-25 2025-06-18 2025-03-26 2024-11-05].freeze
    TOOLS = {
      "check" => ["Check Ruby without executing it. Returns first error and possible edit.", {}, []],
      "map" => ["Resolved methods, callers, effects and locations. Focus on an exact method ID.", {"focus"=>"string","compact"=>"boolean"}, []],
      "catalog" => ["Look up a receiver or method such as Array#include?.", {"query"=>"string"}, ["query"]],
      "context" => ["Build task context with selected catalog notes.", {"task"=>"string","focus"=>"string"}, ["task"]],
      "repair" => ["Preview supported compiler fixes and recheck. Set apply=true to write after validation. Run native tests afterward.", {"apply"=>"boolean"}, []]
    }.freeze

    def self.call(arguments)
      write = arguments.delete("--allow-write")
      raise ArgumentError, Commands::HELP.fetch("mcp") unless arguments.one? && !arguments.first.start_with?("-")
      server = new(arguments.first, allow_write: !!write)
      protocol = $stdout.dup
      begin
        $stdout.reopen($stderr)
        $stdin.each_line do |line|
          reply = server.respond(line)
          next unless reply
          protocol.puts JSON.generate(reply)
          protocol.flush
        end
      ensure
        $stdout.reopen(protocol)
        protocol.close
      end
    end

    def initialize(entry, allow_write: false)
      @entry = entry
      @compiler = CompilerService.new(entry)
      @allow_write = allow_write
      @state = :new
    end

    def respond(line)
      request = JSON.parse(line)
      return error(nil,-32600,"Invalid request") unless request.is_a?(Hash) && request["jsonrpc"] == "2.0" && request["method"].is_a?(String)
      method = request["method"]
      unless request.key?("id")
        @state = :ready if method == "notifications/initialized" && @state == :starting
        return
      end
      id = request["id"]
      return error(nil,-32600,"Invalid id") unless id.is_a?(String) || id.is_a?(Integer)
      params = request.fetch("params",{})
      return error(id,-32602,"Expected parameters object") unless params.is_a?(Hash)
      result = case method
      when "initialize"
        return error(id,-32600,"Already initialized") unless @state == :new
        version = params["protocolVersion"]
        return error(id,-32602,"Missing protocol version") unless version.is_a?(String)
        @state = :starting
        {protocolVersion: VERSIONS.include?(version) ? version : VERSIONS.first,
         capabilities: {tools: {}}, serverInfo: {name:"rustyruby",version:"0.0.1"}}
      when "ping" then {}
      else
        return error(id,-32002,"Initialize first") unless @state == :ready
        case method
        when "tools/list" then {tools: definitions}
        when "tools/call" then invoke(params)
        else return error(id,-32601,"Method not found")
        end
      end
      {jsonrpc:"2.0", id:id, result:result}
    rescue JSON::ParserError
      error(nil,-32700,"Parse error")
    rescue ArgumentError => e
      error(id,-32602,e.message)
    end

    private

    def error(id,code,message)
      {jsonrpc:"2.0", id:id, error:{code:code,message:message}}
    end

    def definitions
      TOOLS.map do |name,(description,fields,required)|
        if name == "repair" && !@allow_write
          description = "Preview supported compiler fixes. This server cannot apply edits."
          fields = {}
        end
        {name:name, description:description, annotations:{readOnlyHint: name != "repair" || !@allow_write},
         inputSchema:{type:"object",properties:fields.transform_values { |type| {type:type} },
                      required:required,additionalProperties:false}}
      end
    end

    def invoke(params)
      name = params["name"]
      _,fields,required = TOOLS.fetch(name) { raise ArgumentError, "Unknown tool" }
      args = params.fetch("arguments",{})
      raise ArgumentError, "Invalid arguments" unless args.is_a?(Hash) && (required - args.keys).empty?
      args.each do |key,value|
        valid = case fields[key]
        when "string" then value.is_a?(String)
        when "boolean" then [true,false].include?(value)
        end
        raise ArgumentError, "Invalid argument: #{key}" unless valid
      end
      if name == "repair"
        raise ArgumentError, "Write access disabled" if args.key?("apply") && !@allow_write
        result = RepairLoop.new(@entry).run(apply: args["apply"] == true)
        @compiler = CompilerService.new(@entry) if result[:applied].any?
        content(RepairLoop.format(result),result[:ok])
      else
        reply = @compiler.respond(JSON.generate(args.merge("op"=>name)))
        body = reply.fetch(:result,reply.except(:id))
        content(body.is_a?(String) ? body : JSON.generate(body),reply[:ok])
      end
    rescue SystemCallError => e
      content(e.message,false)
    end

    def content(text,ok)
      {content:[{type:"text",text:text}],isError:!ok}
    end
  end
end
