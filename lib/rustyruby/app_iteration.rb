module RustyRuby
  module AppIteration
    ITERATION_METHODS = %i[each_with_index times upto].freeze

    def iteration_call(node)
      node = node.body.body.first while node.is_a?(Prism::ParenthesesNode) && node.body&.body&.one?
      node if node.is_a?(Prism::CallNode) && node.receiver && ITERATION_METHODS.include?(node.name)
    end

    def iteration_parameters(call, maximum)
      block = call.block
      reject(call, "#{call.name} requires a block; Enumerator objects are not supported") unless block.is_a?(Prism::BlockNode)
      params = block.parameters
      declaration = params&.parameters if params.is_a?(Prism::BlockParametersNode)
      if params && (!params.is_a?(Prism::BlockParametersNode) || !params.locals.empty? ||
          (declaration && (declaration.requireds != declaration.compact_child_nodes ||
            declaration.requireds.size > maximum || !declaration.requireds.all? { |param| param.is_a?(Prism::RequiredParameterNode) })))
        reject(block, "#{call.name} accepts at most #{maximum} simple block parameters")
      end
      names = declaration&.requireds.to_a.map(&:name)
      reject(block, "duplicate iteration parameter") unless names.uniq == names
      reject(block, "expected ordinary iteration block statements") unless block.body.nil? || block.body.is_a?(Prism::StatementsNode)
      [names, block.body&.body || []]
    end

    def iteration_body(nodes, env)
      nodes.map do |node|
        if [Prism::IntegerNode, Prism::FloatNode, Prism::StringNode, Prism::SymbolNode,
            Prism::NilNode, Prism::TrueNode, Prism::FalseNode, Prism::LocalVariableReadNode].any? { |klass| node.is_a?(klass) }
          "let _ = &(#{expr(node, env).last});"
        else
          statement(node, env)
        end
      end.join("\n")
    end

    def iteration_expr(call, env, discard: false)
      return unless iteration_call(call)
      if call.name == :each_with_index
        array_each_with_index(call, env, discard: discard)
      else
        integer_iteration(call, env, discard: discard)
      end
    end

    def integer_iteration(call, env, discard:)
      expected_args = call.name == :times ? 0 : 1
      reject(call, "#{call.name} requires #{expected_args} argument#{expected_args == 1 ? '' : 's'}") unless args(call).size == expected_args
      type, receiver = owned(call.receiver, env)
      require_present(call.receiver, type, call.name)
      type_mismatch(call.receiver, :int, type, context: "#{call.name} receiver") unless type == :int
      limit = nil
      if call.name == :upto
        limit_type, limit = owned(args(call).first, env)
        type_mismatch(args(call).first, :int, limit_type, context: "upto limit") unless limit_type == :int
      end
      names, body = iteration_parameters(call, 1)
      inner = names.empty? ? env.dup : env.merge(names.first => :int)
      compiled = result_iteration(call, env, inner) { iteration_body(body, inner) }
      item = names.empty? ? "_r2r_item" : "mut #{var(names.first)}"
      range = call.name == :times ? "0_i64..r2r_receiver" : "r2r_receiver..=r2r_limit"
      bound = limit ? "let r2r_limit = #{limit};" : ""
      result = discard ? "()" : "r2r_receiver"
      [discard ? :nil : :int, "{ let r2r_receiver = #{receiver}; #{bound} for #{item} in #{range} {\n#{compiled}\n} #{result} }"]
    end

    def array_each_with_index(call, env, discard:)
      reject(call, "each_with_index takes no arguments") unless args(call).empty?
      type, receiver = expr(call.receiver, env)
      base = type.is_a?(Array) && type.first == :ref ? type.last : type
      require_present(call.receiver, base, "each_with_index")
      reject(call.receiver, "each_with_index currently requires a typed Array") unless base.is_a?(Array) && base.first == :vec && base.last
      names, body = iteration_parameters(call, 2)
      reference = direct_local_reference(call.receiver)
      local = env[reference.name] if reference
      shared = local.is_a?(Array) && local.first == :shared
      setup = if shared
        "let r2r_receiver = std::rc::Rc::clone(&#{var(reference.name)});"
      else
        _, receiver = owned(call.receiver, env)
        "let r2r_receiver = #{receiver};"
      end
      member = base.last
      copy = %i[int u64 float bool symbol].include?(member)
      nested_array = shared && member.is_a?(Array) && member.first == :vec
      inner = env.dup
      bindings = []
      if names[0]
        inner[names[0]] = (shared || copy) && !nested_array ? member : [:ref, member]
        item = nested_array ? "&r2r_item" : (!shared && copy ? "*r2r_item" : "r2r_item")
        bindings << "let mut #{var(names[0])} = #{item};"
      end
      if names[1]
        inner[names[1]] = :int
        index = checked_runtime_value(call, "i64::try_from(r2r_index).ok()", "iteration index outside i64 range")
        bindings << "let mut #{var(names[1])} = #{index};"
      end
      compiled = result_iteration(call, env, inner) { iteration_body(body, inner) }
      body_code = bindings.join("\n") + "\n" + compiled
      loop_code = if shared
        advance = checked_runtime_value(call, "r2r_index.checked_add(1)", "iteration index overflow")
        # The item snapshot ends the RefCell borrow before user code can append.
        <<~RUST
          let mut r2r_index: usize = 0;
          loop {
              let r2r_next = { r2r_receiver.borrow().get(r2r_index).cloned() };
              let Some(r2r_item) = r2r_next else { break; };
              #{bindings.join("\n")}
              r2r_index = #{advance};
              #{compiled}
          }
        RUST
      else
        "for (r2r_index, r2r_item) in r2r_receiver.iter().enumerate() {\n#{body_code}\n}"
      end
      return_handle = shared && call.equal?(@iteration_return_target)
      result_type = discard ? :nil : (return_handle ? local : base)
      result = if discard
        "()"
      elsif return_handle || !shared
        "r2r_receiver"
      else
        "{ let r2r_value = r2r_receiver.borrow().to_vec(); r2r_value }"
      end
      [result_type, "{ #{setup} #{loop_code} #{result} }"]
    end
  end
end
