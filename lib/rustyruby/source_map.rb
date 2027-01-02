# frozen_string_literal: true

require "json"
require "prism"
require "set"

module RustyRuby
  # This index never loads Ruby code. Its edges are navigation candidates,
  # never evidence for the effect checker or for skipping tests.
  class SourceMap
    COVERAGE = "Lexical candidates only. Dynamic, inherited and ambiguous calls may be unresolved."
    Definition = Data.define(:owner, :kind, :name, :file, :line, :node) do
      def id = owner.empty? ? name.to_s : "#{owner}#{kind}#{name}"
    end

    def self.call(path, json: false, compact: false, focus: nil, effects: nil, directional: false)
      raise ArgumentError, "--source cannot infer effects" if effects
      index = new(path)
      report = index.report(focus, compact)
      puts(json ? JSON.generate(report) : index.text(report, directional: directional))
    end

    def initialize(path)
      @path = path
      @definitions = Hash.new { |h, k| h[k] = [] }
      @includes = Hash.new { |h, k| h[k] = [] }
      @owners = Set.new
      @files = files(path)
      @files.each { |file, relative| parse(file, relative) }
    end

    def report(focus, compact)
      raise ArgumentError, "unknown method #{focus.inspect}" if focus && !@definitions.key?(focus)
      index_calls unless compact && !focus
      ids = focus ? neighborhood(focus) : @definitions.keys
      rows = ids.uniq.sort.flat_map do |id|
        @definitions.fetch(id).map { |d| row(d, compact) }
      end
      {version: 1, mode: "source", coverage: COVERAGE, root: @path, files: @files.size,
       focus: focus, methods: rows}.compact
    end

    def text(report, directional: false)
      focus = report[:focus] if directional
      lines = report[:methods].flat_map do |method|
        label = "#{method[:id]} #{method[:file]}:#{method[:line]}"
        label.prepend(CLIOutput.direction(method[:id], focus, @callers[focus], @callees[focus])) if focus
        label += " (ambiguous)" if method[:ambiguous]
        next [label] unless method[:callees]
        unresolved = method[:unresolved].map { |r| "#{r[:name]}@#{r[:line]}" }
        [label, "  callers: #{method[:callers].join(', ')}  callees: #{method[:callees].join(', ')}",
         ("  unresolved: #{unresolved.join(', ')}" unless unresolved.empty?)].compact
      end
      [COVERAGE, *lines].join("\n")
    end

    def search(term)
      @definitions.keys.sort.filter_map do |id|
        next unless id.downcase.include?(term.downcase)
        {id: id, definitions: @definitions[id].map { |d| "#{d.file}:#{d.line}" }}
      end
    end

    def describe(id, detail)
      entries = @definitions.fetch(id) { raise ArgumentError, "unknown method #{id.inspect}" }
      raise ArgumentError, "ambiguous definition #{id}, narrow the path" unless entries.one?
      item = entries.first
      result = {id: id, location: "#{item.file}:#{item.line}"}
      case detail
      when "sig" then result[:signature] = "#{id}(#{item.node.parameters&.slice})"
      when "body" then result[:body] = item.node.slice
      when "callers"
        index_calls
        result.merge!(coverage: COVERAGE, callers: @callers[id].sort)
      when "example"
        raise ArgumentError, "examples are indexed for built-ins only"
      end
      result
    end

    private

    def files(path)
      return {path => File.basename(path)} if File.file?(path)
      raise ArgumentError, "no such source: #{path}" unless File.directory?(path)
      names = Dir.glob("**/*.rb", base: path).sort
      raise ArgumentError, "no Ruby files under #{path}" if names.empty?
      names.to_h { |name| [File.join(path, name), name] }
    end

    def parse(file, relative)
      result = Prism.parse_file(file)
      if (error = result.errors.first)
        raise Unsupported.new(error.message, path: file, line: error.location.start_line, kind: :syntax)
      end
      scan(result.value, relative, "", "#")
    end

    def scan(node, file, scope, kind)
      case node
      when Prism::ModuleNode, Prism::ClassNode
        path = node.constant_path.slice
        owner = path.start_with?("::") ? path.delete_prefix("::") : [scope, path].reject(&:empty?).join("::")
        @owners << owner
        scan(node.body, file, owner, "#") if node.body
      when Prism::SingletonClassNode
        scan(node.body, file, scope, ".") if node.expression.is_a?(Prism::SelfNode) && node.body
      when Prism::DefNode then record(node, file, scope, kind)
      when Prism::CallNode then record_includes(node, scope) unless kind == "."
      when Prism::ProgramNode, Prism::StatementsNode
        scan_statements(node, file, scope, kind)
      end
    end

    def scan_statements(node, file, scope, kind)
      node.compact_child_nodes.each do |child|
        if child.is_a?(Prism::CallNode) && child.receiver.nil? && child.arguments.nil?
          kind = :module_function if child.name == :module_function
          kind = "#" if %i[public private protected].include?(child.name) && kind == :module_function
        end
        scan(child, file, scope, kind)
      end
    end

    def record(node, file, scope, kind)
      if kind == :module_function
        record(node, file, scope, "#") unless node.receiver
        kind = "."
      end
      return if node.receiver && !node.receiver.is_a?(Prism::SelfNode)
      item = Definition.new(scope, node.receiver ? "." : kind, node.name, file, node.location.start_line, node)
      @definitions[item.id] << item
    end

    def record_includes(node, scope)
      return unless node.name == :include && !node.receiver
      node.arguments&.arguments.to_a.each do |arg|
        @includes[scope] << arg.name.to_s if arg.is_a?(Prism::ConstantReadNode)
      end
    end

    def lexical_owner(scope, constant)
      parts = scope.split("::")
      loop do
        name = [*parts, constant].join("::")
        return name if @owners.include?(name)
        break if parts.empty?
        parts.pop
      end
    end

    def instance_targets(scope, name, visited = Set.new)
      return [] unless visited.add?(scope)
      local = scope.empty? ? name.to_s : "#{scope}##{name}"
      return [local] if @definitions.key?(local)
      @includes.fetch(scope, []).flat_map do |constant|
        owner = lexical_owner(scope, constant)
        owner ? instance_targets(owner, name, visited) : []
      end
    end

    def target(method, call)
      return if %i[send public_send __send__].include?(call.name)
      receiver = call.receiver
      if !receiver || receiver.is_a?(Prism::SelfNode)
        if method.kind == "#"
          candidates = instance_targets(method.owner, call.name)
          return candidates.first if candidates.one?
        else
          return "#{method.owner}.#{call.name}"
        end
      elsif receiver.is_a?(Prism::ConstantReadNode)
        owner = lexical_owner(method.owner, receiver.name)
        "#{owner}.#{call.name}" if owner
      end
    end

    def index_calls
      return if @callees
      @callees = Hash.new { |h, k| h[k] = Set.new }
      @callers = Hash.new { |h, k| h[k] = Set.new }
      @unresolved = Hash.new { |h, k| h[k] = [] }
      @definitions.each_value do |entries|
        entries.each { |method| walk(method) } if entries.one?
      end
    end

    def walk(method)
      nodes = [method.node.body].compact
      until nodes.empty?
        node = nodes.pop
        next if [Prism::DefNode, Prism::ModuleNode, Prism::ClassNode, Prism::SingletonClassNode].any? { |k| node.is_a?(k) }
        nodes.concat(node.compact_child_nodes.reverse)
        next unless node.is_a?(Prism::CallNode)
        id = target(method, node)
        if id && @definitions.fetch(id, []).one?
          @callees[method.id] << id
          @callers[id] << method.id
        else
          @unresolved[method.id] << {name: node.name.to_s, line: node.location.start_line}
        end
      end
    end

    def neighborhood(id)
      raise ArgumentError, "ambiguous definition #{id}" unless @definitions.fetch(id).one?
      [id, *@callers[id], *@callees[id]]
    end

    def row(item, compact)
      data = {id: item.id, file: item.file, line: item.line}
      return data.merge(ambiguous: true) unless @definitions.fetch(item.id).one?
      return data if compact
      data.merge(callers: @callers[item.id].sort, callees: @callees[item.id].sort,
                 unresolved: @unresolved[item.id])
    end
  end
end
