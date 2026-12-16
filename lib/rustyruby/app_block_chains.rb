module RustyRuby
  module AppBlockChains
    BLOCK_CHAIN_METHODS = %i[tap then yield_self].freeze

    def block_chain_call(node)
      node = block_chain_part(node)
      node if node.is_a?(Prism::CallNode) && node.receiver && !node.safe_navigation? && BLOCK_CHAIN_METHODS.include?(node.name)
    end

    def shared_block_chain(node, env)
      return unless block_chain_call(node)
      type, value = raw_expr(node, env)
      [type, value] if type.is_a?(Array) && type.first == :shared
    end

    def block_chain_expr(call, env)
      return unless block_chain_call(call)
      reject(call, "#{call.name} takes no arguments") unless args(call).empty?
      reject(call, "#{call.name} requires a block with one simple parameter") unless call.block.is_a?(Prism::BlockNode)
      names, body = iteration_parameters(call, 1)
      reject(call.block, "#{call.name} requires one simple block parameter") unless names.one?
      reject_block_chain_control(call.block, call.name)

      type, receiver = block_chain_receiver(call, env)
      name = names.first
      inner = env.merge(name => type)
      original = fresh_owned_name("r2r_chain_receiver")
      keep_receiver = call.name == :tap
      prefix = keep_receiver || body.empty? ? body : body[0...-1]
      statements, result = with_result_control do
        statements = prefix.map { |part| block_chain_statement(part, inner) }
        result = if keep_receiver
          [type, original]
        elsif body.empty?
          [:nil, "()"]
        else
          tail_type, tail_value = block_chain_result(body.last, inner)
          [tail_type, mark(body.last, tail_value)]
        end
        [statements, result]
      end
      merge_owned_moves(env, inner)
      result_type, value = result
      [type, result_type].each do |inferred|
        if inferred.is_a?(Array) && inferred.flatten.include?(nil)
          reject(call, "cannot infer #{call.name} collection element types; populate the collection inside the block or use a typed receiver")
        end
      end
      binding = keep_receiver ? "#{original}.clone()" : original
      [result_type, <<~RUST.strip]
        {
          let #{original} = #{receiver};
          let mut #{var(name)} = #{binding};
          #{statements.join("\n")}
          #{materialize_result(value)}
        }
      RUST
    end

    private

    def block_chain_part(node)
      node = node.body.body.first while node.is_a?(Prism::ParenthesesNode) && node.body&.body&.one?
      node
    end

    def block_chain_receiver(call, env)
      handle = block_chain_handle(call.receiver, env)
      return handle if handle

      raw_type, = expr(call.receiver, env)
      type = raw_type.is_a?(Array) && raw_type.first == :ref ? raw_type.last : raw_type
      if type.is_a?(Array) && type.first == :object && @objects.fetch(type.last)[:methods].key?(call.name)
        reject(call, "blocks passed to a user-defined #{call.name} are unsupported")
      end
      if affine_type?(type) || type == :unit || (type.is_a?(Array) && %i[surface native].include?(type.first))
        reject(call.receiver, "#{call.name} requires a receiver that can be passed to its block safely")
      end
      if type.is_a?(Array) && type.first == :vec
        if raw_type != type || direct_local_reference(call.receiver)
          reject(call.receiver, "#{call.name} cannot preserve the identity of this borrowed Array")
        end
        _, receiver = owned(call.receiver, env)
        return [[:shared, type], "std::rc::Rc::new(std::cell::RefCell::new(#{receiver}))"]
      end
      owned(call.receiver, env)
    end

    def block_chain_handle(node, env)
      reference = direct_local_reference(node)
      type = env[reference.name] if reference
      return [type, "std::rc::Rc::clone(&#{var(reference.name)})"] if type.is_a?(Array) && type.first == :shared
      shared_block_chain(node, env)
    end

    def block_chain_statement(node, env)
      node = block_chain_part(node)
      case node
      when Prism::ArrayNode, Prism::HashNode, Prism::InterpolatedStringNode, Prism::RangeNode,
           Prism::IndexOperatorWriteNode, Prism::ParenthesesNode, Prism::InstanceVariableReadNode,
           Prism::ConstantReadNode, Prism::BeginNode, Prism::SelfNode
        "let _ = &(#{discarded_expr(node, env)});"
      else
        iteration_body([node], env)
      end
    end

    def block_chain_result(node, env)
      node = block_chain_part(node)
      handle = block_chain_handle(node, env)
      return handle if handle
      append = block_chain_append(node, env)
      return append if append
      if node.is_a?(Prism::LocalVariableWriteNode)
        assignment = statement(node, env)
        type = env.fetch(node.name)
        if type.is_a?(Array) && type.first == :shared
          return [type, "{ #{assignment} std::rc::Rc::clone(&#{var(node.name)}) }"]
        end
        type, code = local_value(node.name, env, node)
        if affine_type?(type)
          consume_local(node, env)
          return [type, "{ #{assignment} #{code} }"]
        end
        return [type, "{ #{assignment} (#{code}).clone() }"]
      end
      type, code = expr(node, env)
      if type.is_a?(Array) && type.first == :ref && type.last.is_a?(Array) && type.last.first == :vec
        reject(node, "cannot preserve the identity of this borrowed Array as a block result")
      end
      return [:nil, "{ #{code}; () }"] if type == :unit
      owned(node, env)
    end

    def block_chain_append(node, env)
      return unless node.is_a?(Prism::CallNode) && node.name == :<< && !node.block && args(node).one?
      reference = direct_local_reference(node.receiver)
      handle = block_chain_handle(node.receiver, env) if reference
      return unless handle && handle.first.last.first == :vec
      type, receiver = handle
      argument = args(node).first
      reject(argument, "cannot rebind the Array receiver in its append argument") if local_reassigned?(argument, reference.name)
      [type, "{ let r2r_append_receiver = #{receiver}; #{statement(node, env)} r2r_append_receiver }"]
    end

    def reject_block_chain_control(node, method)
      case node
      when Prism::BreakNode, Prism::NextNode, Prism::ReturnNode, Prism::RedoNode, Prism::RetryNode
        reject(node, "#{node.type.to_s.delete_suffix('_node')} in a #{method} block is unsupported")
      end
      node.compact_child_nodes.each { |child| reject_block_chain_control(child, method) }
    end
  end
end
