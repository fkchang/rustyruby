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
        type, = expr(call.receiver, env)
        base = type.is_a?(Array) && type.first == :ref ? type.last : type
        base.is_a?(Array) && base.first == :hash ? hash_each_with_index(call, env, base, discard: discard) : array_each_with_index(call, env, discard: discard)
      else
        integer_iteration(call, env, discard: discard)
      end
    end

    def hash_each_with_index(call, env, type, discard:)
      reject(call, "each_with_index takes no arguments") unless args(call).empty?
      reject(call.receiver, "Hash#each_with_index requires known key and value types") unless type[1] && type[2]
      parameters, body = hash_index_parameters(call)
      _, receiver = owned(call.receiver, env)
      inner = env.dup
      bindings = []
      if parameters.first.is_a?(Prism::MultiTargetNode)
        key, value = parameters.first.lefts.map(&:name)
        inner[key], inner[value] = type[1], type[2]
        bindings << "let mut #{var(key)} = r2r_key;"
        bindings << "let mut #{var(value)} = r2r_value;"
      elsif parameters.first
        name = parameters.first.name
        inner[name] = [:pair, type[1], type[2]]
        bindings << "let mut #{var(name)} = (r2r_key, r2r_value);"
      end
      if parameters[1]
        name = parameters[1].name
        inner[name] = :int
        index = checked_runtime_value(call, "i64::try_from(r2r_index).ok()", "iteration index outside i64 range")
        bindings << "let mut #{var(name)} = #{index};"
      end
      compiled = result_iteration(call, env, inner) { iteration_body(body, inner) }
      result = discard ? "()" : "r2r_receiver"
      code = "{ let r2r_receiver = #{receiver}; for (r2r_index, (r2r_key, r2r_value)) in r2r_receiver.iter().enumerate() {\n#{bindings.join("\n")}\n#{compiled}\n} #{result} }"
      [discard ? :nil : type, code]
    end

    def hash_index_parameters(call)
      block = call.block
      reject(call, "Hash#each_with_index requires a block") unless block.is_a?(Prism::BlockNode)
      params = block.parameters
      declaration = params.parameters if params.is_a?(Prism::BlockParametersNode)
      reject(block, "Hash#each_with_index accepts at most two simple parameters") if params &&
        (!declaration || !params.locals.empty? || declaration.requireds != declaration.compact_child_nodes || declaration.requireds.size > 2)
      parameters = declaration&.requireds || []
      if parameters.first.is_a?(Prism::MultiTargetNode)
        pair = parameters.first
        reject(pair, "expected (key, value) destructuring") unless pair.lefts.size == 2 && pair.rest.nil? && pair.rights.empty? &&
          pair.lefts.all? { |item| item.is_a?(Prism::RequiredParameterNode) }
      elsif parameters.first && !parameters.first.is_a?(Prism::RequiredParameterNode)
        reject(parameters.first, "expected a pair parameter")
      end
      reject(parameters[1], "expected an index parameter") if parameters[1] && !parameters[1].is_a?(Prism::RequiredParameterNode)
      names = parameters.flat_map { |param| param.is_a?(Prism::MultiTargetNode) ? param.lefts.map(&:name) : param.name }
      reject(block, "duplicate Hash iteration parameter") unless names.uniq == names
      reject(block, "expected ordinary Hash iteration statements") unless block.body.nil? || block.body.is_a?(Prism::StatementsNode)
      [parameters, block.body&.body || []]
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
      type, = expr(call.receiver, env)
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
