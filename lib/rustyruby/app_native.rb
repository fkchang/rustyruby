module RustyRuby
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
      dependencies = {entry.crate_name => entry.respond_to?(:requirement) ? entry.requirement : entry.version}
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
      unless call.receiver
        candidates = @conversions.native_types.values.select do |surface|
          surface.is_a?(Conversions::NativeSurface) && surface.operations.fetch(call.name, []).any? { |operation| operation.on == :scope }
        end
        reject(call, "ambiguous native scope #{call.name}") if candidates.length > 1
        return native_surface_call(call, env, candidates.first, :scope, "") if candidates.one?
        return nil
      end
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
      if surface.lifecycle
        if @native_lifecycle_owner && @native_lifecycle_owner != surface.lifecycle_owner
          reject(call, "conflicting application runtime owners")
        end
        @native_lifecycle_owner = surface.lifecycle_owner
        @native_lifecycle ||= surface.lifecycle
        {surface.crate_name => surface.requirement, **surface.dependencies}.each do |crate, requirement|
          reject(call, "conflicting versions for crate #{crate}") if @dependencies.key?(crate) && @dependencies[crate] != requirement
          @dependencies[crate] = requirement
        end
      end
      entries = surface.operations.fetch(call.name, [])
      reject(call, "unknown native operation #{call.name}") if entries.empty?
      operation = entries.find { |candidate| candidate.on == receiver_kind }
      reject(call, "native operation #{call.name} requires #{entries.map(&:on).join(' or ')} receiver") unless operation
      missing = operation.requires - @native_capabilities.to_a
      reject(call, "native operation #{call.name} requires #{missing.join(', ')} scope") unless missing.empty?
      nested = operation.exclusive & @native_capabilities.to_a
      reject(call, "nested #{nested.join(', ')} scope is unsupported") unless nested.empty?
      actual = args(call).dup
      keywords = {}
      if actual.last.is_a?(Prism::KeywordHashNode)
        keyword_node = actual.pop
        reject(keyword_node, "native operation #{call.name} does not accept keywords") if operation.keywords.empty?
        keyword_node.elements.each do |pair|
          reject(pair, "native operation #{call.name} requires literal keyword arguments") unless
            pair.is_a?(Prism::AssocNode) && pair.key.is_a?(Prism::SymbolNode)
          key = pair.key.unescaped.to_sym
          reject(pair.key, "unknown keyword #{key} for #{call.name}") unless operation.keywords.key?(key)
          reject(pair.key, "duplicate keyword #{key} for #{call.name}") if keywords.key?(key)
          expected = operation.keywords.fetch(key).first
          type, value = owned(pair.value, env)
          reject(pair.value, "keyword #{key} for #{call.name} expects #{expected}") unless type == surface.tag(expected)
          keywords[key] = value
        end
      end
      operation.keywords.each do |key, (_type, optional)|
        reject(call, "missing keyword #{key} for #{call.name}") unless optional || keywords.key?(key)
      end
      reject(call, "native operation #{call.name} expects #{operation.args.length} arguments") unless actual.length == operation.args.length
      values = actual.zip(operation.args).map do |node, expected|
        type, value = owned(node, env)
        reject(node, "native operation #{call.name} expects #{expected}") unless type == surface.tag(expected)
        value
      end
      bindings = []
      if operation.keywords.any?
        if receiver_kind != :class
          receiver_value = operation.receiver_mode == :borrow ? "&(#{receiver})" : receiver
          bindings << "let r2r_receiver = #{receiver_value};"
          receiver = "r2r_receiver"
        end
        values = values.each_with_index.map do |value, index|
          bindings << "let r2r_arg_#{index} = #{value};"
          "r2r_arg_#{index}"
        end
        keywords = keywords.each_with_index.to_h do |(key, value), index|
          bindings << "let r2r_kw_#{index} = #{value};"
          [key, "r2r_kw_#{index}"]
        end
      end
      context = operation.contextual ? [@native_capabilities] : []
      if operation.yielded
        arity = operation.block_arity
        names, body = block_parts(call, arity)
        reject_owned_native_capture(call.block, env)
        param = names.empty? ? nil : var(names.first)
        inner = names.empty? ? env.dup : env.merge(names.first => surface.tag(operation.yielded))
        previous = @native_capabilities
        @native_capabilities = operation.scope.to_set
        begin
          compiled_body = result_iteration(call, env, inner, callback: true) { body.map { |part| statement(part, inner) }.join("\n") }
        ensure
          @native_capabilities = previous
        end
        code = operation.keywords.empty? ?
          operation.lower.call(receiver, values, param, compiled_body, *context) :
          operation.lower.call(receiver, values, keywords, param, compiled_body, *context)
      else
        reject(call, "native operation #{call.name} does not take a block") if call.block
        code = operation.keywords.empty? ?
          operation.lower.call(receiver, values, *context) :
          operation.lower.call(receiver, values, keywords, *context)
      end
      if operation.execution
        code = surface.execution_lowering.call(code, @native_capabilities)
      end
      type = surface.tag(operation.result)
      reject(call, "native operation #{call.name} must produce Rust code") unless code.is_a?(String) && !code.empty?
      code = "{ #{bindings.join(' ')} #{code} }" unless bindings.empty?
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
