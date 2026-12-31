module RustyRuby
  # Control flow and method definitions for the typed program lowerer.
  module AppRules
    def helper_call(call, env)
      method = @methods[call.name]
      return nil unless method && call.receiver.nil?
      return block_helper_call(call, env, method) if call.block
      @method_map&.link(@helper_compiling&.last, method.name)
      @effects&.resolve(call, method.name, method)

      parameters = helper_parameters(method)
      @helper_signatures ||= {}
      @helper_compiling ||= []
      reject(call, "recursive helper #{call.name}") if @helper_compiling.include?(call.name)
      values, bindings = bound_helper_arguments(call, parameters, env)
      check_contract_inputs(method, values)
      types = values.map(&:first)
      if (signature = @helper_signatures[call.name])
        helper_argument_mismatch(call, parameters, signature, values) unless signature == types
      else
        @helper_signatures[call.name] = types
        compile_app_helper(method, parameters, types)
      end
      invocation = "#{app_helper_name(method)}(#{values.map { |value| value[1] }.join(', ')})"
      [@helper_returns.fetch(call.name), with_argument_bindings(bindings, invocation)]
    end

    def helper_arguments(actual, env)
      actual.map { |argument| helper_argument(argument, env, *expr(argument, env)) }
    end

    def helper_argument(argument, env, type, value)
      base = type.is_a?(Array) && type.first == :ref ? type.last : type
      reject(argument, "opaque native value cannot be passed to a helper") if base.is_a?(Array) && base.first == :surface
      reject(argument, "a field that has only held nil has no type yet; assign it a value before passing it to a method") if holds_unresolved_optional?(base)
      if affine_type?(base)
        reject(argument, "cannot move a borrowed Result") if base != type
        consume_local(direct_local_reference(argument), env)
        [base, value]
      elsif [:int, :float, :u64, :bool].include?(base)
        [base, base == type ? value : "*(#{value})"]
      else
        [[:ref, base], base == type ? "&(#{value})" : value]
      end
    end

    def rule_statement(node, env)
      case node
      when Prism::CaseNode
        case_statement(node, env)
      when Prism::CaseMatchNode
        "#{result_match(node, env, value: false).last};"
      when Prism::MatchPredicateNode
        "let _ = #{pattern_predicate(node, env).last};"
      when Prism::WhileNode, Prism::UntilNode
        loop_statement(node, env)
      when Prism::IfNode, Prism::UnlessNode
        conditional_statement(node, env)
      when Prism::ReturnNode
        reject(node, "return outside helper") unless @helper_compiling&.any?
        items = args(node)
        reject(node, "expected at most one return value") if items.length > 1
        type, code = items.empty? ? [:nil, "()"] : helper_return_value(items.first, env)
        app_helper_return_type(node, type)
        "return #{code};"
      when Prism::NextNode
        reject(node, "next takes no value") unless args(node).empty?
        "continue;"
      when Prism::BreakNode
        break_statement(node, env)
      end
    end

    def rule_expr(node, env)
      return nil unless node.is_a?(Prism::IfNode) || node.is_a?(Prism::UnlessNode)
      if (branch = helper_block_branch(node, env))
        selected = branch.first
        return [:nil, "()"] unless selected
        return rule_expr(selected, env) unless selected.is_a?(Prism::StatementsNode)
        inner = env.dup
        type, code = app_branch_value(selected, inner, node)
        merge_owned_moves(env, inner)
        return [type || :nil, "{ #{code} }"]
      end

      yes_env = env.dup
      no_env = env.dup
      predicate, yes_prefix, no_prefix = app_condition(node, env, yes_env, no_env)
      yes_type, yes_code = with_result_control { app_branch_value(node.statements, yes_env, node) }
      no_type, no_code = with_result_control { app_consequent_value(node.consequent, no_env, node) }
      merge_owned_moves(env, yes_env, no_env)
      if yes_type && no_type
        type_mismatch(node, yes_type, no_type, context: "conditional branch result") unless yes_type == no_type
      end
      result_type = yes_type || no_type
      reject(node, "conditional has no result") unless result_type
      [result_type, mark(node, "if #{predicate} {\n#{app_indent([yes_prefix, yes_code].compact.join("\n"))}\n} else {\n#{app_indent([no_prefix, no_code].compact.join("\n"))}\n}")]
    end

    private

    def subject_case(node, env, value:)
      reject(node, "case requires a subject and at least one when") unless node.predicate && node.conditions.any?
      subject_type, subject = owned(node.predicate, env)
      reject(node.predicate, "case subject must be an Integer, String, Symbol, or Boolean") unless %i[int string symbol bool].include?(subject_type)
      reject(node, "case expression requires else") if value && !node.else_clause
      branch_envs = []
      branch_types = []
      arms = node.conditions.map do |branch|
        reject(branch, "when requires at least one condition") if branch.conditions.empty?
        predicate = branch.conditions.map { |condition| case_condition(condition, subject_type) }.join(" || ")
        code, type, inner = case_branch(branch, env, value: value)
        branch_envs << inner
        branch_types << type if type
        "if #{predicate} {\n#{app_indent(code)}\n}"
      end
      if node.else_clause
        code, type, inner = case_branch(node.else_clause, env, value: value)
        branch_envs << inner
        branch_types << type if type
        arms << "{\n#{app_indent(code)}\n}"
      end
      merge_owned_moves(env, *branch_envs)
      if value
        reject(node, "case branches must return the same type") unless branch_types.uniq.size == 1
      end
      code = arms.join(" else ")
      code += ";" unless value
      [value ? branch_types.first : nil, "{ let r2r_case = #{subject}; #{code} }"]
    end

    def case_branch(branch, env, value:)
      inner = env.dup
      if value
        type, code = with_result_control { app_branch_value(branch.statements, inner, branch) }
        [code, type, inner]
      else
        [with_result_control { app_branch_statements(branch.statements, inner) }, nil, inner]
      end
    end

    def case_statement(node, env)
      subject_case(node, env, value: false).last
    end

    def case_expr(node, env)
      subject_case(node, env, value: true)
    end

    def case_condition(node, type)
      if node.is_a?(Prism::RangeNode)
        reject(node, "when range requires an Integer subject and two literal Integer bounds") unless type == :int && node.left && node.right
        lower = case_integer_literal(node.left)
        upper = case_integer_literal(node.right)
        return "(r2r_case >= #{lower} && r2r_case #{node.exclude_end? ? '<' : '<='} #{upper})"
      end
      case_literal(node)
      literal_type, code = owned(node, {})
      type_mismatch(node, type, literal_type, context: "when condition") unless type == literal_type
      "r2r_case == #{code}"
    end

    def case_integer_literal(node)
      case_literal(node)
      type, code = owned(node, {})
      reject(node, "when range bounds must be literal Integers") unless type == :int
      code
    end

    def case_literal(node)
      return if [Prism::IntegerNode, Prism::StringNode, Prism::SymbolNode, Prism::TrueNode, Prism::FalseNode].any? { |kind| node.is_a?(kind) }
      return if node.is_a?(Prism::CallNode) && node.name == :-@ && node.receiver.is_a?(Prism::IntegerNode) && args(node).empty? && !node.block
      reject(node, "when conditions must be literals or bounded Integer ranges")
    end

    def loop_call?(node)
      node.is_a?(Prism::CallNode) && node.receiver.nil? && node.name == :loop && args(node).empty? && node.block.is_a?(Prism::BlockNode)
    end

    def loop_call(node, env, value:)
      reject(node.block, "loop does not accept block parameters") if node.block.parameters
      body = node.block.body
      reject(node.block, "expected ordinary loop statements") unless body.nil? || body.is_a?(Prism::StatementsNode)
      inner = env.dup
      compiled, scope = lower_in_break_scope(:loop) do
        result_iteration(node, env, inner) { app_branch_statements(body, inner) }
      end
      reject(node, "loop expression requires break") if value && !scope[:type]
      code = "loop {\n#{app_indent(compiled)}\n}"
      [scope[:type] || :nil, value ? code : "#{code};"]
    end

    def break_statement(node, env)
      scope = @ruby_break_scopes&.last
      reject(node, "break outside a supported loop") unless scope
      arguments = args(node)
      reject(node, "break accepts at most one value") if arguments.size > 1
      reject(node, "break with a value requires loop do/end") if arguments.any? && scope[:kind] != :loop
      type, code = arguments.empty? ? [:nil, "()"] : owned(arguments.first, env)
      if scope[:type] && scope[:type] != type
        type_mismatch(node, scope[:type], type, context: "loop break value")
      end
      scope[:type] ||= type
      scope[:kind] == :loop ? "break #{code};" : "break;"
    end

    def lower_in_break_scope(kind)
      @ruby_break_scopes ||= []
      scope = {kind: kind, type: nil}
      @ruby_break_scopes << scope
      [yield, scope]
    ensure
      @ruby_break_scopes.pop
    end

    def reject_callback_break(node)
      return unless node.block.is_a?(Prism::BlockNode)
      pending = [node.block]
      until pending.empty?
        child = pending.pop
        reject(child, "break in a callback block is unsupported") if child.is_a?(Prism::BreakNode)
        pending.concat(child.compact_child_nodes)
      end
    end

    def condition_boolean(node, type, code)
      return "*(#{code})" if type == [:ref, :bool]
      return code if type == :bool
      predicate = node
      while predicate.is_a?(Prism::ParenthesesNode) && predicate.body&.body&.one?
        predicate = predicate.body.body.first
      end
      # =~ returns a character offset. Zero is a successful match.
      if predicate.is_a?(Prism::CallNode) && predicate.name == :=~ && type == [:option, :int]
        return "(#{code}).is_some()"
      end
      return logical_truth(type, code) if logical_condition?(predicate)
      boolean_condition(node, type)
    end

    def loop_statement(node, env)
      reject(node, "post-test loops are unsupported") if node.begin_modifier?
      before_condition = env.dup
      type, condition = result_iteration(node, before_condition, env) { expr(node.predicate, env) }
      condition = condition_boolean(node.predicate, type, condition)
      condition = "!(#{condition})" if node.is_a?(Prism::UntilNode)
      # Existing locals are mutable across iterations; declarations within a
      # loop are scoped to its body and cannot become available afterward.
      inner = env.dup
      body, = lower_in_break_scope(:condition) do
        result_iteration(node, env, inner) { app_branch_statements(node.statements, inner) }
      end
      "while #{condition} {\n#{app_indent(body)}\n}"
    end

    # Return the local whose presence is proven and the branch where it is present.
    def presence_guard(node, env, borrowed: false)
      name, present = presence_test(node.predicate, env, borrowed: borrowed)
      [name, present != node.is_a?(Prism::UnlessNode)] if name
    end

    def presence_test(test, env, borrowed: true)
      return unless test.is_a?(Prism::CallNode) && !test.safe_navigation? && !test.block
      local = test.receiver
      if %i[== !=].include?(test.name) && args(test).one?
        other = args(test).first
        local, other = other, local if local.is_a?(Prism::NilNode)
        return unless other.is_a?(Prism::NilNode)
      elsif test.name != :nil? || !args(test).empty?
        return
      end
      return unless local.is_a?(Prism::LocalVariableReadNode)
      type = env[local.name]
      return unless optional_value?(type) && (borrowed || type.first == :option)
      [local.name, test.name == :!=]
    end

    def app_condition(node, env, yes_env, no_env)
      condition = node.predicate
      if (guard = presence_guard(node, env, borrowed: true))
        name, present_when_true = guard
        type = env.fetch(name)
        type = type.last if type.first == :ref
        value = var(name)
        prefix = "let #{value} = #{value}.as_ref().unwrap();"
        if present_when_true
          yes_env[name] = [:ref, type.last]
          return ["!(#{value}.is_none())", prefix, nil]
        end
        no_env[name] = [:ref, type.last]
        return ["#{value}.is_none()", nil, prefix]
      end
      if condition.is_a?(Prism::LocalVariableReadNode) &&
          (type = env[condition.name]).is_a?(Array) && type.first == :option
        name = condition.name
        value = var(name)
        # Some(false) and None both take Ruby's false branch.
        truthy = type.last == :bool ? "#{value}.unwrap_or(false)" : "#{value}.is_some()"
        if node.is_a?(Prism::UnlessNode)
          no_env[name] = [:ref, type.last]
          return ["!(#{truthy})", nil, "let #{value} = #{value}.as_ref().unwrap();"]
        end
        yes_env[name] = [:ref, type.last]
        return [truthy, "let #{value} = #{value}.as_ref().unwrap();", nil]
      end
      predicate_type, predicate = expr(condition, env)
      yes_env.replace(env)
      no_env.replace(env)
      predicate = condition_boolean(condition, predicate_type, predicate)
      if logical_condition?(condition)
        name = logical_guard(condition, env)
        if name && !local_reassigned?(condition.right, name)
          positive = condition.is_a?(Prism::AndNode) != node.is_a?(Prism::UnlessNode)
          branch = positive ? yes_env : no_env
          prefix = narrow_logical_local(name, var(name), branch)
          predicate = "!(#{predicate})" if node.is_a?(Prism::UnlessNode)
          return [predicate, positive ? prefix : nil, positive ? nil : prefix]
        end
      end
      predicate = "!(#{predicate})" if node.is_a?(Prism::UnlessNode)
      [predicate, nil, nil]
    end

    def helper_parameters(method)
      app_helper_name(method)
      params = method.parameters
      return [] if params.nil?
      reject(method, "expected required, optional, or keyword parameters without splats") unless params.is_a?(Prism::ParametersNode) &&
        params.rest.nil? && params.posts.empty? && params.keyword_rest.nil? &&
        params.requireds.all? { |param| param.is_a?(Prism::RequiredParameterNode) } &&
        params.optionals.all? { |param| param.is_a?(Prism::OptionalParameterNode) } &&
        params.keywords.all? { |param| param.is_a?(Prism::RequiredKeywordParameterNode) || param.is_a?(Prism::OptionalKeywordParameterNode) }
      parameters = params.requireds + params.optionals + params.keywords
      names = parameters.map(&:name)
      if params.block
        reject(params.block, "expected a named &block parameter") unless params.block.name
        names << params.block.name
      end
      reject(method, "duplicate parameter") unless names.uniq == names
      parameters.each do |param|
        reject(param, "unsupported helper parameter name") unless param.name.to_s.match?(/\A[a-z_][a-zA-Z0-9_]*\z/)
        next unless param.is_a?(Prism::OptionalParameterNode) || param.is_a?(Prism::OptionalKeywordParameterNode)
        reject(param.value, "default values must be scalar literals") unless scalar_default?(param.value)
      end
      parameters
    end

    def scalar_default?(node)
      return true if [Prism::IntegerNode, Prism::FloatNode, Prism::StringNode, Prism::SymbolNode,
        Prism::TrueNode, Prism::FalseNode].any? { |kind| node.is_a?(kind) }
      node.is_a?(Prism::CallNode) && node.name == :-@ &&
        (node.receiver.is_a?(Prism::IntegerNode) || node.receiver.is_a?(Prism::FloatNode)) &&
        args(node).empty? && !node.block
    end

    def bound_helper_arguments(call, parameters, env, constructor: false, with_block: false)
      supplied = args(call)
      keyword_hash = supplied.last if supplied.last.is_a?(Prism::KeywordHashNode)
      positional = keyword_hash ? supplied[0...-1] : supplied
      reject(call, "keyword arguments must follow positional arguments") if positional.any? { |node| node.is_a?(Prism::KeywordHashNode) }
      ordinary = parameters.reject { |param| keyword_parameter?(param) }
      required = ordinary.count { |param| param.is_a?(Prism::RequiredParameterNode) }
      reject(call, "wrong number of positional arguments for #{call.name}") unless (required..ordinary.size).cover?(positional.size)
      chosen = {}
      evaluation = []
      positional.each_with_index do |node, index|
        chosen[ordinary[index].name] = node
        evaluation << node
      end
      (keyword_hash&.elements || []).each do |pair|
        reject(pair, "keyword splats and dynamic keyword keys are unsupported") unless pair.is_a?(Prism::AssocNode) && pair.key.is_a?(Prism::SymbolNode)
        name = pair.key.unescaped.to_sym
        reject(pair, "unknown keyword #{name} for #{call.name}") unless parameters.any? { |param| keyword_parameter?(param) && param.name == name }
        reject(pair, "duplicate keyword #{name} for #{call.name}") if chosen.key?(name)
        chosen[name] = pair.value
        evaluation << pair.value
      end
      parameters.each do |param|
        if !chosen.key?(param.name) && param.is_a?(Prism::RequiredKeywordParameterNode)
          reject(call, "missing required keyword #{param.name} for #{call.name}")
        end
      end
      defaults = []
      parameters.each do |param|
        next if chosen.key?(param.name)
        if param.respond_to?(:value)
          chosen[param.name] = param.value
          defaults << param.value
        end
      end
      ordered = parameters.map { |param| chosen.fetch(param.name) }
      inputs = evaluation + defaults
      values = if with_block
        inputs.map { |arg| helper_block_argument(arg, env) }
      elsif constructor
        inputs.map { |arg| owned(arg, env) }
      else
        helper_arguments(inputs, env)
      end
      arguments = values.zip(inputs).map { |(type, code), node| [type, code, node] }
      return [arguments, []] if ordered == inputs

      bindings = []
      lowered = {}
      arguments.each do |type, code, node|
        name = fresh_owned_name("r2r_argument")
        bindings << [name, code]
        lowered[node] = [type, name, node]
      end
      [ordered.map { |node| lowered.fetch(node) }, bindings]
    end

    # Match keeps temporary borrows alive through the call while evaluating
    # out-of-order arguments once in the order the caller wrote them.
    def with_argument_bindings(bindings, invocation)
      return invocation if bindings.empty?
      names, expressions = bindings.transpose
      "match (#{expressions.join(', ')},) { (#{names.join(', ')},) => { #{invocation} } }"
    end

    def keyword_parameter?(param)
      param.is_a?(Prism::RequiredKeywordParameterNode) || param.is_a?(Prism::OptionalKeywordParameterNode)
    end

    def helper_argument_mismatch(call, parameters, expected, values)
      index = expected.zip(values.map(&:first)).index { |left, right| left != right }
      type_mismatch(values[index][2], expected[index], values[index][0], context: "argument #{parameters[index].name} to #{call.name}")
    end

    def compile_app_helper(method, parameters, types, key: method.name, function: app_helper_name(method),
                           extra_env: {}, receiver: nil, block_scope: AppHelperBlocks::HelperBlockScope.new, identity: key)
      @functions ||= {}
      @helper_returns ||= {}
      @helper_compiling << identity
      parent_declared_result = @declared_result
      parent_control_depth = @result_control_depth
      @result_control_depth = 0
      parent_return = @app_active_return
      parent_break_scopes = @ruby_break_scopes
      @ruby_break_scopes = []
      parent_capabilities = @native_capabilities
      @native_capabilities = Set.new
      @app_active_return = nil
      begin
        env = parameters.map(&:name).zip(types).to_h.merge(extra_env)
        env[AppHelperBlocks::HELPER_BLOCK] = block_scope
        env[method.parameters.block.name] = block_scope if method.parameters&.block
        body = case method.body
        when Prism::BeginNode then [method.body]
        when Prism::StatementsNode then method.body.body
        else reject(method, "expected ordinary method statements")
        end
        plan_local_storage(method) unless block_scope.callback
        find_local_hashes(method)
        find_indexed_characters(method.body, env)
        @declared_result, body = result_declaration(body)
        reject(method, "empty helper body") if body.empty?
        if (last = body.index { |part| helper_block_branch_terminates?(part, env) })
          body = body.take(last + 1)
        end
        parameter_bindings = mutable_string_parameters(env, parameters.map(&:name), body)
        parameters.each do |param|
          type = env[param.name]
          next unless optional_value?(type) && type.first == :ref
          next unless body.any? { |part| local_reassigned?(part, param.name) }
          env[param.name] = type.last
          parameter_bindings << "let mut #{var(param.name)} = (*#{var(param.name)}).clone();"
        end
        lines = parameter_bindings + body[0...-1].map { |node| statement(node, env) }
        tail = body.last
        if tail.is_a?(Prism::ReturnNode) || helper_block_branch_terminates?(tail, env)
          lines << statement(tail, env)
          inferred = @app_active_return
        elsif tail.is_a?(Prism::CaseMatchNode) && app_terminates?(method.body)
          lines << statement(tail, env)
          inferred = @app_active_return
        elsif tail.is_a?(Prism::IfNode) || tail.is_a?(Prism::UnlessNode)
          if tail.consequent && app_terminates?(tail.statements) &&
              app_consequent_terminates?(tail.consequent)
            lines << statement(tail, env)
            inferred = @app_active_return
          else
            type, code = rule_expr(tail, env)
            app_helper_return_type(tail, type)
            lines << mark(tail, materialize_result(code))
            inferred = type
          end
        else
          type, code = if block_scope.callback
            helper_block_tail(tail, env)
          elsif @local_storage[tail] == :move && env[tail.name] == :string
            expr(tail, env)
          elsif tail.is_a?(Prism::LocalVariableReadNode) && env[tail.name].is_a?(Array) && env[tail.name].first == :vec
            expr(tail, env) # Move the final local collection into the return value.
          else
            owned(tail, env)
          end
          app_helper_return_type(tail, type)
          lines << mark(tail, materialize_result(code))
          inferred = type
        end
        result = @app_active_return || inferred
        reject(method, "cannot infer helper return type") unless result
        check_contract_result(method, result)
        @method_map&.signature(identity, types.map { |type| type_name(type) }, type_name(result))
        @helper_returns[key] = result
        signature = parameters.zip(types).map do |param, type|
          "mut #{var(param.name)}: #{rust_type(type)}"
        end.join(', ')
        signature = [receiver, signature, helper_block_parameter(block_scope)].compact.reject(&:empty?).join(", ")
        @functions[key] = mark(method, "fn #{function}(#{signature}) -> #{rust_type(result)} {\n#{app_indent(lines.join("\n"))}\n}")
      ensure
        @declared_result = parent_declared_result
        @result_control_depth = parent_control_depth
        @helper_compiling.pop
        @app_active_return = parent_return
        @ruby_break_scopes = parent_break_scopes
        @native_capabilities = parent_capabilities
      end
    end

    def app_helper_return_type(node, type)
      type_mismatch(node, @declared_result, type, context: "declared Result return") if @declared_result && @declared_result != type
      reject(node, "opaque native value cannot be returned from a helper") if type.is_a?(Array) && type.first == :surface
      reject(node, "a field that has only held nil has no type yet; assign it a value before returning it from a method") if holds_unresolved_optional?(type)
      if @app_active_return && @app_active_return != type
        reject(node, "conflicting helper return types")
      end
      @app_active_return = type
    end

    def helper_return_value(node, env)
      return helper_block_tail(node, env) if env[AppHelperBlocks::HELPER_BLOCK]&.callback
      owned(node, env)
    end

    def conditional_statement(node, env)
      if (branch = helper_block_branch(node, env))
        selected = branch.first
        return conditional_statement(selected, env) if selected && !selected.is_a?(Prism::StatementsNode)
        return app_branch_statements(selected, env)
      end
      yes_env, no_env = env.dup, env.dup
      predicate, yes_prefix, no_prefix = app_condition(node, env, yes_env, no_env)
      yes = with_result_control { app_branch_statements(node.statements, yes_env) }
      no = node.consequent && with_result_control { app_consequent_statements(node.consequent, no_env) }
      merge_owned_moves(env, yes_env, no_env)
      code = "if #{predicate} {\n#{app_indent([yes_prefix, yes].compact.join("\n"))}\n}"
      code += " else {\n#{app_indent([no_prefix, no].compact.join("\n"))}\n}" if no

      # A nil guard makes the following path non-nil only if its nil branch
      # unconditionally exits the current iteration or helper invocation.
      guard = presence_guard(node, env)
      if guard && !guard.last && node.consequent.nil? && app_terminates?(node.statements)
        name = guard.first
        env[name] = env.fetch(name).last
        code += "\nlet #{var(name)} = #{var(name)}.unwrap();"
      end
      code
    end

    def app_branch_statements(statements, env)
      (statements&.body || []).map { |child| statement(child, env) }.join("\n")
    end

    def app_consequent_statements(node, env)
      case node
      when Prism::ElseNode then app_branch_statements(node.statements, env)
      when Prism::IfNode, Prism::UnlessNode then conditional_statement(node, env)
      else reject(node, "unsupported conditional branch")
      end
    end

    def app_branch_value(statements, env, origin)
      body = statements&.body || []
      reject(origin, "empty conditional branch") if body.empty?
      prefix = body[0...-1].map { |child| statement(child, env) }
      last = body.last
      if last.is_a?(Prism::ReturnNode) || last.is_a?(Prism::BreakNode)
        prefix << statement(last, env)
        [nil, prefix.join("\n")]
      elsif last.is_a?(Prism::CaseMatchNode) && app_terminates?(statements)
        prefix << statement(last, env)
        [nil, prefix.join("\n")]
      elsif last.is_a?(Prism::IfNode) || last.is_a?(Prism::UnlessNode)
        type, code = rule_expr(last, env)
        [type, (prefix << mark(last, materialize_result(code))).join("\n")]
      else
        type, code = owned(last, env)
        [type, (prefix << mark(last, materialize_result(code))).join("\n")]
      end
    end

    def app_consequent_value(node, env, origin)
      case node
      when Prism::ElseNode then app_branch_value(node.statements, env, origin)
      when Prism::IfNode, Prism::UnlessNode then rule_expr(node, env)
      else reject(origin, "conditional result requires else")
      end
    end

    def app_terminates?(statements)
      last = statements&.body&.last
      case last
      when Prism::ReturnNode, Prism::NextNode, Prism::BreakNode then true
      when Prism::CaseMatchNode
        last.conditions.all? { |arm| app_terminates?(arm.statements) } &&
          (!last.else_clause || app_terminates?(last.else_clause.statements))
      when Prism::IfNode, Prism::UnlessNode
        last.consequent && app_terminates?(last.statements) &&
          app_consequent_terminates?(last.consequent)
      else false
      end
    end

    def app_consequent_terminates?(node)
      case node
      when Prism::ElseNode then app_terminates?(node.statements)
      when Prism::IfNode, Prism::UnlessNode
        app_terminates?(node.statements) && node.consequent &&
          app_consequent_terminates?(node.consequent)
      else false
      end
    end

    def app_indent(code)
      code.to_s.lines.map { |line| "    #{line.chomp}" }.join("\n")
    end

    # End borrow guards in the value expression before enclosing locals drop.
    def materialize_result(code)
      "let r2r_result = #{code};\nr2r_result"
    end

    def app_helper_name(method)
      name = method.name.to_s
      reject(method, "unsupported helper name #{name}") unless name.match?(/\A[a-z_][a-zA-Z0-9_]*[?=]?\z/)
      return "predicate_#{name.chop}" if name.end_with?("?")
      return "writer_#{name.chop}" if name.end_with?("=")
      "rule_#{name}"
    end
  end
end
