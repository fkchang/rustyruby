module Ruby2Rust
  # Imports typed Rust values from the conversion registry.
  module AppNative
    def native_import(call)
      return false unless call.is_a?(Prism::CallNode) && call.receiver.nil? && call.name == :rust_import

      values = args(call)
      options = values.last
      unless !call.block && values.length == 2 && values.first.is_a?(Prism::StringNode) &&
          options.is_a?(Prism::KeywordHashNode) && options.elements.length == 1 &&
          options.elements.first.is_a?(Prism::AssocNode) &&
          options.elements.first.key.is_a?(Prism::SymbolNode) &&
          options.elements.first.key.unescaped == 'as' &&
          options.elements.first.value.is_a?(Prism::SymbolNode)
        reject(call, 'expected rust_import "crate::Type", as: :Type')
      end
      path = values.first.unescaped
      name = options.elements.first.value.unescaped
      reject(call, "invalid native alias #{name}") unless name.match?(/\A[A-Z][a-zA-Z0-9_]*\z/)
      registry = @conversions.respond_to?(:native_types) && @conversions.native_types
      entry = registry && registry[path]
      reject(call, "unknown native import #{path}") unless entry
      reject(call, "native import #{path} must name a Rust type") unless path.match?(/\A[a-zA-Z_][a-zA-Z0-9_]*(?:::[a-zA-Z_][a-zA-Z0-9_]*)+\z/)
      alias_name = name.to_sym
      if @native_imports.key?(alias_name) || @records.key?(alias_name) || @components.key?(alias_name) ||
          %i[ARGV STDIN Data Phlex].include?(alias_name)
        reject(call, "conflicting native alias #{name}")
      end
      dependencies = {entry.crate_name => entry.version}
      dependencies.merge!(entry.dependencies) if entry.respond_to?(:dependencies)
      dependencies.each do |crate, version|
        if (existing = @dependencies[crate]) && existing != version
          reject(call, "conflicting versions for crate #{crate}")
        end
      end
      @native_imports[alias_name] = path
      @dependencies.merge!(dependencies)
      if entry.is_a?(Conversions::NativeSurface) && entry.helper_items
        @runtime[:"surface_#{path}"] ||= entry.helper_items
      end
      true
    end

    def native_expr(call, env)
      return nil unless call.receiver
      return nil if call.name == :nil?
      if call.receiver.is_a?(Prism::ConstantReadNode) && (path = @native_imports[call.receiver.name])
        entry = @conversions.native_types.fetch(path)
        return native_surface_call(call, env, entry, :class, path) if entry.is_a?(Conversions::NativeSurface)
        method = entry.methods[call.name]
        reject(call, "unknown native method #{call.name} on #{call.receiver.name}") unless method
        reject(call, "native method #{call.name} requires one String argument") unless args(call).length == 1 && !call.block
        type, argument = borrowing(args(call).first, env)
        reject(args(call).first, "native method #{call.name} requires a String") unless type == :string
        return [[:option, [:native, path]], "{ let r2r_native: Option<#{path}> = #{path}::#{method}(#{argument}).ok(); r2r_native }"]
      end

      if native_surface_receiver?(call.receiver, env)
        type, receiver = expr(call.receiver, env)
        if type.is_a?(Array) && type.first == :surface
          surface = @conversions.native_types.fetch(type[1])
          return native_surface_call(call, env, surface, type[2], receiver)
        end
      end

      # Let other expression handlers process ordinary receivers. Calling a
      # field on an optional native value, however, is always a type error.
      return nil unless native_receiver?(call.receiver, env)
      type, receiver = borrowing(call.receiver, env)
      if type.is_a?(Array) && type.first == :option && native_type?(type.last)
        reject(call, "native value may be nil; guard it before reading #{call.name}")
      end
      return nil unless native_type?(type)
      entry = @conversions.native_types.fetch(type.last)
      field = entry.fields[call.name]
      reject(call, "unknown native field #{call.name}") unless field
      reject(call, "native field #{call.name} takes no arguments or block") unless args(call).empty? && !call.block
      [:u64, "{ let r2r_field: u64 = (#{receiver}).#{field}; r2r_field }"]
    end

    def native_type?(type)
      type.is_a?(Array) && type.length == 2 && type.first == :native
    end

    def surface_scoped?(type)
      type.is_a?(Array) && type.first == :surface &&
        @conversions.native_types[type[1]]&.scoped?(type[2])
    end

    private

    def native_surface_receiver?(node, env)
      case node
      when Prism::ConstantReadNode
        path = @native_imports[node.name]
        path && @conversions.native_types[path].is_a?(Conversions::NativeSurface)
      when Prism::LocalVariableReadNode
        type = env[node.name]
        type.is_a?(Array) && type.first == :surface
      when Prism::CallNode
        native_surface_receiver?(node.receiver, env)
      else false
      end
    end

    def native_surface_call(call, env, surface, receiver_kind, receiver)
      entries = surface.operations.fetch(call.name, [])
      reject(call, "unknown native operation #{call.name}") if entries.empty?
      operation = entries.find { |candidate| candidate.on == receiver_kind }
      reject(call, "native operation #{call.name} requires #{entries.map(&:on).join(' or ')} receiver") unless operation
      actual = args(call)
      reject(call, "native operation #{call.name} expects #{operation.args.length} arguments") unless actual.length == operation.args.length
      values = actual.zip(operation.args).map do |node, expected|
        type, value = owned(node, env)
        reject(node, "native operation #{call.name} expects #{expected}") unless type == surface.tag(expected)
        value
      end
      if operation.block
        names, body = block_parts(call, 1)
        param = var(names.first)
        inner = env.merge(names.first => surface.tag(operation.result))
        compiled_body = body.map { |part| statement(part, inner) }.join("\n")
        code = operation.lower.call(receiver, values, param, compiled_body)
        type = :unit
      else
        reject(call, "native operation #{call.name} does not take a block") if call.block
        code = operation.lower.call(receiver, values)
        type = surface.tag(operation.result)
      end
      reject(call, "native operation #{call.name} must produce Rust code") unless code.is_a?(String) && !code.empty?
      [type, mark(call, code)]
    end

    def native_receiver?(node, env)
      if node.is_a?(Prism::CallNode) && node.receiver.is_a?(Prism::ConstantReadNode)
        return @native_imports.key?(node.receiver.name)
      end
      return false unless node.is_a?(Prism::LocalVariableReadNode)
      type = env[node.name]
      type = type.last while type.is_a?(Array) && [:ref, :option].include?(type.first)
      native_type?(type)
    end
  end
end
