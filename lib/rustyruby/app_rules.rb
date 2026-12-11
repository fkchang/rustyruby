module RustyRuby
  # Control flow and first-order helpers for the typed program lowerer.
  module AppRules
    def helper_call(call, env)
      method = @methods[call.name]
      return nil unless method && call.receiver.nil? && !call.block

      parameters = helper_parameters(method)
      actual = args(call)
      reject(call, "wrong number of arguments for #{call.name}") unless actual.length == parameters.length
      @helper_signatures ||= {}
      @helper_compiling ||= []
      reject(call, "recursive helper #{call.name}") if @helper_compiling.include?(call.name)
      values = helper_arguments(actual, env)
      types = values.map(&:first)
      if (signature = @helper_signatures[call.name])
        reject(call, "conflicting argument types for #{call.name}") unless signature == types
      else
        @helper_signatures[call.name] = types
        compile_app_helper(method, parameters, types)
      end
      [@helper_returns.fetch(call.name), "#{app_helper_name(method)}(#{values.map(&:last).join(', ')})"]
    end

    def helper_arguments(actual, env)
      actual.map do |argument|
        type, value = expr(argument, env)
        base = type.is_a?(Array) && type.first == :ref ? type.last : type
        reject(argument, "opaque native value cannot be passed to a helper") if base.is_a?(Array) && base.first == :surface
        if [:int, :float, :u64, :bool].include?(base)
          [base, base == type ? value : "*(#{value})"]
        else
          [[:ref, base], base == type ? "&(#{value})" : value]
        end
      end
    end

    def rule_statement(node, env)
      case node
      when Prism::WhileNode, Prism::UntilNode
        loop_statement(node, env)
      when Prism::IfNode, Prism::UnlessNode
        conditional_statement(node, env)
      when Prism::ReturnNode
        reject(node, "return outside helper") unless @helper_compiling&.any?
        items = args(node)
        reject(node, "expected one return value") unless items.length == 1
        type, code = owned(items.first, env)
        app_helper_return_type(node, type)
        "return #{code};"
      when Prism::NextNode
        reject(node, "next takes no value") unless args(node).empty?
        "continue;"
      end
    end

    def rule_expr(node, env)
      return nil unless node.is_a?(Prism::IfNode) || node.is_a?(Prism::UnlessNode)

      yes_env = env.dup
      no_env = env.dup
      predicate, yes_prefix, no_prefix = app_condition(node, env, yes_env, no_env)
      yes_type, yes_code = app_branch_value(node.statements, yes_env, node)
      no_type, no_code = app_consequent_value(node.consequent, no_env, node)
      if yes_type && no_type
        reject(node, "conflicting branch result types") unless yes_type == no_type
      end
      result_type = yes_type || no_type
      reject(node, "conditional has no result") unless result_type
      [result_type, mark(node, "if #{predicate} {\n#{app_indent([yes_prefix, yes_code].compact.join("\n"))}\n} else {\n#{app_indent([no_prefix, no_code].compact.join("\n"))}\n}")]
    end

    private

    def loop_statement(node, env)
      reject(node, "post-test loops are unsupported") if node.begin_modifier?
      type, condition = expr(node.predicate, env)
      type, condition = :bool, "*(#{condition})" if type == [:ref, :bool]
      reject(node.predicate, "expected boolean loop condition") unless type == :bool
      condition = "!(#{condition})" if node.is_a?(Prism::UntilNode)
      # Existing locals are mutable across iterations; declarations within a
      # loop are scoped to its body and cannot become available afterward.
      body = app_branch_statements(node.statements, env.dup)
      "while #{condition} {\n#{app_indent(body)}\n}"
    end

    def app_condition(node, env, yes_env, no_env)
      condition = node.predicate
      if condition.is_a?(Prism::CallNode) && condition.name == :nil? &&
          condition.receiver.is_a?(Prism::LocalVariableReadNode) && args(condition).empty? && !condition.block &&
          (type = env[condition.receiver.name]).is_a?(Array) && type.first == :option
        name = condition.receiver.name
        value = var(name)
        prefix = "let #{value} = #{value}.as_ref().unwrap();"
        if node.is_a?(Prism::UnlessNode)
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
      predicate_type, predicate = :bool, "*(#{predicate})" if predicate_type == [:ref, :bool]
      reject(condition, "expected boolean condition") unless predicate_type == :bool
      predicate = "!(#{predicate})" if node.is_a?(Prism::UnlessNode)
      [predicate, nil, nil]
    end

    def helper_parameters(method)
      app_helper_name(method)
      params = method.parameters
      return [] if params.nil?
      reject(method, "expected simple required parameters") unless params.is_a?(Prism::ParametersNode) &&
        params.optionals.empty? && params.rest.nil? && params.posts.empty? &&
        params.keywords.empty? && params.keyword_rest.nil? && params.block.nil? &&
        params.requireds.all? { |param| param.is_a?(Prism::RequiredParameterNode) }
      names = params.requireds.map(&:name)
      reject(method, "duplicate parameter") unless names.uniq == names
      params.requireds.each do |param|
        reject(param, "unsupported helper parameter name") unless param.name.to_s.match?(/\A[a-z_][a-zA-Z0-9_]*\z/)
      end
      params.requireds
    end

    def compile_app_helper(method, parameters, types, key: method.name, function: app_helper_name(method), extra_env: {}, receiver: nil)
      @functions ||= {}
      @helper_returns ||= {}
      @helper_compiling << key
      parent_return = @app_active_return
      parent_capabilities = @native_capabilities
      @native_capabilities = Set.new
      @app_active_return = nil
      begin
        env = parameters.map(&:name).zip(types).to_h.merge(extra_env)
        body = case method.body
        when Prism::BeginNode then [method.body]
        when Prism::StatementsNode then method.body.body
        else reject(method, "expected ordinary method statements")
        end
        reject(method, "empty helper body") if body.empty?
        lines = body[0...-1].map { |node| statement(node, env) }
        tail = body.last
        if tail.is_a?(Prism::ReturnNode)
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
          type, code = if tail.is_a?(Prism::LocalVariableReadNode) && env[tail.name].is_a?(Array) && env[tail.name].first == :vec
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
        @helper_returns[key] = result
        signature = parameters.zip(types).map do |param, type|
          "mut #{var(param.name)}: #{rust_type(type)}"
        end.join(', ')
        signature = [receiver, signature].compact.reject(&:empty?).join(", ")
        @functions[key] = mark(method, "fn #{function}(#{signature}) -> #{rust_type(result)} {\n#{app_indent(lines.join("\n"))}\n}")
      ensure
        @helper_compiling.pop
        @app_active_return = parent_return
        @native_capabilities = parent_capabilities
      end
    end

    def app_helper_return_type(node, type)
      reject(node, "opaque native value cannot be returned from a helper") if type.is_a?(Array) && type.first == :surface
      if @app_active_return && @app_active_return != type
        reject(node, "conflicting helper return types")
      end
      @app_active_return = type
    end

    def conditional_statement(node, env)
      yes_env, no_env = env.dup, env.dup
      predicate, yes_prefix, no_prefix = app_condition(node, env, yes_env, no_env)
      yes = app_branch_statements(node.statements, yes_env)
      no = node.consequent && app_consequent_statements(node.consequent, no_env)
      code = "if #{predicate} {\n#{app_indent([yes_prefix, yes].compact.join("\n"))}\n}"
      code += " else {\n#{app_indent([no_prefix, no].compact.join("\n"))}\n}" if no

      # A nil guard makes the following path non-nil only if its nil branch
      # unconditionally exits the current iteration or helper invocation.
      guarded = node.is_a?(Prism::IfNode) && node.consequent.nil? &&
        node.predicate.is_a?(Prism::CallNode) && node.predicate.name == :nil? &&
        args(node.predicate).empty? &&
        node.predicate.receiver.is_a?(Prism::LocalVariableReadNode) &&
        app_terminates?(node.statements)
      if guarded
        name = node.predicate.receiver.name
        type = env[name]
        if type.is_a?(Array) && type.first == :option
          env[name] = type.last
          code += "\nlet #{var(name)} = #{var(name)}.unwrap();"
        end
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
      if last.is_a?(Prism::ReturnNode)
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
      when Prism::ReturnNode, Prism::NextNode then true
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
      reject(method, "unsupported helper name #{name}") unless name.match?(/\A[a-z_][a-zA-Z0-9_]*\??\z/)
      name.end_with?("?") ? "predicate_#{name.chop}" : "rule_#{name}"
    end
  end
end
