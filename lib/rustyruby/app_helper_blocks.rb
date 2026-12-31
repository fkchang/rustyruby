module RustyRuby
  module AppHelperBlocks
    HELPER_BLOCK = Object.new.freeze
    # The first invocation supplies the types for a closure in the caller's scope.
    HelperBlock = Struct.new(:call, :env, :helpers, :capabilities, :types, :result, :closure, keyword_init: true)
    HelperBlockScope = Struct.new(:callback, :used)

    private

    def block_helper_call(call, env, method, key: method.name, function: app_helper_name(method), receiver: nil, extra_env: {})
      @method_map&.link(@helper_compiling&.last, key)
      @effects&.resolve(call, key, method)
      @helper_compiling ||= []
      reject(call, "recursive method #{call.name}") if @helper_compiling.include?(key)
      parameters = helper_parameters(method)
      values, bindings = bound_helper_arguments(call, parameters, env, with_block: true)
      reject(call, "@rbs signatures do not accept blocks") if @contracts[method]
      forwarded, callback = supplied_helper_block(call, env)
      scope = HelperBlockScope.new(callback)
      specialized = fresh_owned_name("r2r_block_#{function}")
      compile_app_helper(method, parameters, values.map(&:first), key: specialized, function: specialized,
        extra_env: extra_env, receiver: receiver && "this: &#{rust_type(extra_env.fetch(AppObjectFields::OBJECT_TYPE))}", block_scope: scope, identity: key)
      receiver = "&(*(#{receiver})).clone()" if receiver
      if receiver && !bindings.empty?
        receiver_name = fresh_owned_name("r2r_receiver")
        bindings.unshift([receiver_name, receiver])
        receiver = receiver_name
      end
      arguments = [receiver, *values.map { |value| value[1] }].compact
      if scope.used
        forwarded.used = true if forwarded
        arguments << (forwarded ? "r2r_block" : "&mut #{callback.closure}")
      end
      [@helper_returns.fetch(specialized), with_argument_bindings(bindings, "#{specialized}(#{arguments.join(', ')})")]
    end

    def supplied_helper_block(call, env)
      case call.block
      when Prism::BlockNode
        iteration_parameters(call, Float::INFINITY)
        [nil, new_helper_block(call, env)]
      when Prism::BlockArgumentNode
        argument = call.block.expression
        return [nil, nil] if argument.is_a?(Prism::NilNode)
        return [nil, new_helper_block(call, env)] if argument.is_a?(Prism::SymbolNode)
        reference = direct_local_reference(argument)
        scope = env[reference.name] if reference
        return [scope, scope.callback] if scope.is_a?(HelperBlockScope)
        reject(call.block, "expected a named &block, &:method, or &nil")
      end
    end

    def new_helper_block(call, env)
      HelperBlock.new(call: call, env: env.dup, helpers: @helper_compiling.dup, capabilities: @native_capabilities)
    end

    def helper_block_parameter(scope)
      return unless scope.used
      types = scope.callback.types.map { |type| rust_type(type) }.join(", ")
      "r2r_block: &mut dyn FnMut(#{types}) -> #{rust_type(scope.callback.result)}"
    end

    def collect_block_argument_aliases(node, names)
      return unless node.is_a?(Prism::YieldNode) || (node.is_a?(Prism::CallNode) && node.block)
      args(node).each do |argument|
        values = argument.is_a?(Prism::KeywordHashNode) ? argument.elements.grep(Prism::AssocNode).map(&:value) : [argument]
        values.each do |value|
          reference = direct_local_reference(value)
          names.add(reference.name) if reference
        end
      end
    end

    # Pass shared containers by handle and snapshot scalar values before the
    # closure borrows caller bindings. Reassignments inside the block can then
    # change the caller's binding without changing the callee's argument.
    def helper_block_argument(argument, env)
      handle = block_chain_handle(argument, env) || shared_expression(argument, env)
      return handle if handle
      type, code = owned(argument, env)
      reject(argument, "opaque native value cannot be passed to a helper") if type.is_a?(Array) && type.first == :surface
      return [type, code] unless array_type?(type)
      [[:shared, type], "std::rc::Rc::new(std::cell::RefCell::new(#{code}))"]
    end

    def shared_expression(node, env)
      type, code = raw_expr(node, env)
      [type, code] if type.is_a?(Array) && type.first == :shared
    end

    def helper_block_expr(node, env)
      if builtin_block_given?(node, env)
        reject(node, "block_given? takes no arguments or block") unless args(node).empty? && !node.block
        return [:bool, (!!env[HELPER_BLOCK]&.callback).to_s]
      end
      local = direct_local_reference(node.receiver)
      scope = env[local.name] if local
      if scope.is_a?(HelperBlockScope)
        return [:bool, scope.callback.nil?.to_s] if node.name == :nil? && args(node).empty? && !node.block
        reject(node, "call the helper block with .call or forward it with &#{local.name}") unless node.name == :call && !node.block
        return invoke_helper_block(node, env, scope)
      end
      forwarded = direct_local_reference(node.block.expression) if node.block.is_a?(Prism::BlockArgumentNode)
      scope = env[forwarded.name] if forwarded
      return forwarded_block_map(node, env, scope) if scope.is_a?(HelperBlockScope) && node.receiver && node.name == :map && args(node).empty?
      nil
    end

    def invoke_helper_block(node, env, scope)
      unless scope&.callback
        operation = node.is_a?(Prism::YieldNode) ? "yield" : "block.call"
        reject(node, "#{operation} requires a supplied block")
      end
      values = args(node).map do |arg|
        reject(arg, "block invocation requires positional arguments without splats") if arg.is_a?(Prism::SplatNode) || arg.is_a?(Prism::KeywordHashNode)
        helper_block_argument(arg, env)
      end
      call_helper_block(node, scope, values)
    end

    def call_helper_block(node, scope, values)
      types = values.map(&:first)
      types.each do |type|
        reject(node, "block arguments must have complete transferable types") if unsupported_helper_block_type?(type)
      end
      callback = scope.callback
      if callback.types && callback.types != types
        reject(node, "a supplied block must receive the same argument count and types at each call", kind: :type_mismatch)
      end
      compile_helper_block(callback, types) unless callback.types
      scope.used = true
      bindings = values.map { |_, code| [fresh_owned_name("r2r_yielded"), code] }
      invocation = "r2r_block(#{bindings.map(&:first).join(', ')})"
      [callback.result, with_argument_bindings(bindings, invocation)]
    end

    def unsupported_helper_block_type?(type)
      affine_type?(type) || (type.is_a?(Array) && (type.flatten.include?(nil) || %i[surface native].include?(type.first)))
    end

    def compile_helper_block(callback, types)
      with_helper_block_context(callback) do
        if callback.call.block.is_a?(Prism::BlockArgumentNode)
          reject(callback.call.block, "&:method requires one yielded argument") unless types.one?
          binding_type = types.first
          item_type = binding_type.is_a?(Array) && binding_type.first == :shared ? binding_type.last : binding_type
          result, code = symbol_block_value(callback.call, callback.env, item_type, binding_type: binding_type)
          bindings = ["v_r2r_symbol_item: #{rust_type(types.first)}"]
        else
          result, code, bindings = inline_helper_block(callback, types)
        end
        reject(callback.call.block, "block return must have a complete transferable type") if unsupported_helper_block_type?(result)
        callback.types = types
        callback.result = result
        callback.closure = "|#{bindings.join(', ')}| {\n#{app_indent(code)}\n}"
      end
    end

    def with_helper_block_context(callback)
      helpers, @helper_compiling = @helper_compiling, callback.helpers.dup
      capabilities, @native_capabilities = @native_capabilities, callback.capabilities
      result, @declared_result = @declared_result, nil
      breaks, @ruby_break_scopes = @ruby_break_scopes, []
      yield
    ensure
      @helper_compiling = helpers
      @native_capabilities = capabilities
      @declared_result = result
      @ruby_break_scopes = breaks
    end

    def inline_helper_block(callback, types)
      call = callback.call
      names, body = iteration_parameters(call, Float::INFINITY)
      validate_helper_block_control(call.block)
      first = types.first
      first = first.last if first.is_a?(Array) && first.first == :shared
      if names.size > 1 && types.one? && array_type?(first)
        reject(call.block, "automatic Array destructuring in a helper block is unsupported. Use an explicit parameter and destructure inside the block.")
      end
      inner = callback.env.dup
      bindings = types.each_with_index.map do |type, index|
        name = names[index]
        inner[name] = type if name
        "#{name ? "mut #{var(name)}" : "_"}: #{rust_type(type)}"
      end
      missing = names.drop(types.size).map do |name|
        inner[name] = :nil
        "let mut #{var(name)} = ();"
      end
      result, code = result_iteration(call, callback.env, inner, callback: true) do
        prefix = iteration_body(body[0...-1], inner)
        type, value = helper_block_tail(body.last, inner)
        [type, [*missing, prefix, materialize_result(value)].join("\n")]
      end
      [result, code, bindings]
    end

    def validate_helper_block_control(node)
      case node
      when Prism::ReturnNode, Prism::NextNode, Prism::RedoNode, Prism::RetryNode
        reject(node, "#{node.type.to_s.delete_suffix('_node')} is unsupported in a helper block")
      end
      node.compact_child_nodes.each { |child| validate_helper_block_control(child) }
    end

    def helper_block_tail(node, env)
      return [:nil, "()"] unless node
      return block_chain_result(node, env) if node.is_a?(Prism::LocalVariableWriteNode)
      handle = block_chain_handle(node, env) || shared_expression(node, env)
      return handle if handle
      type, code = expr(node, env)
      return [:nil, mark(node, "{ #{code}; () }")] if type == :unit
      type, code = owned(node, env)
      [type, mark(node, code)]
    end

    def forwarded_block_map(node, env, scope)
      # An instance method named map still receives ordinary user blocks.
      receiver_type, source = borrowing(node.receiver, env)
      return unless receiver_type.is_a?(Array) && receiver_type.first == :vec && receiver_type.last
      reject(node.block, "map needs a supplied block") unless scope.callback
      result, code = call_helper_block(node.block, scope, [[receiver_type.last, "r2r_item.clone()"]])
      if result.is_a?(Array) && result.first == :shared
        result, code = result.last, "(*(#{code}).borrow()).clone()"
      end
      if (handle = block_chain_handle(node.receiver, env))
        return [[:vec, result], <<~RUST.strip]
          {
            let r2r_source = #{handle.last};
            let mut r2r_index = 0;
            let mut r2r_collected = Vec::new();
            loop {
              let r2r_item = r2r_source.borrow().get(r2r_index).cloned();
              let Some(r2r_item) = r2r_item else { break; };
              r2r_collected.push(#{code});
              r2r_index += 1;
            }
            r2r_collected
          }
        RUST
      end
      array_map_result(node, source, "r2r_item", result, code)
    end

    def helper_block_branch(node, env)
      return unless node.is_a?(Prism::IfNode) || node.is_a?(Prism::UnlessNode)
      truth = helper_block_presence(node.predicate, env)
      return if truth.nil?
      return [node.statements] if truth != node.is_a?(Prism::UnlessNode)
      consequent = node.consequent
      [consequent.is_a?(Prism::ElseNode) ? consequent.statements : consequent]
    end

    def helper_block_branch_terminates?(node, env)
      selected = helper_block_branch(node, env)&.first
      if selected.is_a?(Prism::StatementsNode)
        app_terminates?(selected)
      elsif selected
        helper_block_branch_terminates?(selected, env)
      end
    end

    def helper_block_presence(node, env)
      node = block_chain_part(node)
      if logical_condition?(node)
        left = helper_block_presence(node.left, env)
        return if left.nil?
        return left if left != node.is_a?(Prism::AndNode)
        return helper_block_presence(node.right, env)
      end
      if builtin_block_given?(node, env) && args(node).empty? && !node.block
        return !!env[HELPER_BLOCK]&.callback
      end
      if node.is_a?(Prism::CallNode) && node.name == :! && args(node).empty? && !node.block
        truth = helper_block_presence(node.receiver, env)
        return !truth unless truth.nil?
      end
      if node.is_a?(Prism::CallNode) && node.name == :nil? && args(node).empty? && !node.block
        local = direct_local_reference(node.receiver)
        scope = env[local.name] if local
        return scope.callback.nil? if scope.is_a?(HelperBlockScope)
      end
      reference = direct_local_reference(node)
      scope = env[reference.name] if reference
      !!scope.callback if scope.is_a?(HelperBlockScope)
    end

    def builtin_block_given?(node, env)
      return false unless node.is_a?(Prism::CallNode) && node.receiver.nil? && node.name == :block_given?
      type = env[AppObjectFields::OBJECT_TYPE]
      !@methods.key?(node.name) && !(type && @objects.fetch(type.last)[:methods].key?(node.name))
    end
  end
end
