module RustyRuby
  module AppResults
    RESULT_CONSTANTS = %i[Result Ok Err IOError NilClass].freeze

    def result_type_declaration?(node)
      node.is_a?(Prism::CallNode) && node.name == :of &&
        node.receiver.is_a?(Prism::ConstantReadNode) && node.receiver.name == :Result
    end

    def declared_result_type(node)
      reject(node, "expected Result.of(ValueType, ErrorType)") unless result_type_declaration?(node) && args(node).size == 2 && !node.block
      [:result, *args(node).map { |member| result_member_type(member) }]
    end

    def result_member_type(node)
      reject(node, "nested Result descriptors are not supported yet") if result_type_declaration?(node)
      return :io_error if node.is_a?(Prism::ConstantReadNode) && node.name == :IOError
      return :nil if node.is_a?(Prism::ConstantReadNode) && node.name == :NilClass
      declared_hash_member(node)
    end

    def result_declaration(body)
      first = body.first
      return [nil, body] unless first.is_a?(Prism::CallNode) && !first.receiver && first.name == :returns
      reject(first, "expected returns Result.of(ValueType, ErrorType)") unless args(first).one? && !first.block
      [declared_result_type(args(first).first), body.drop(1)]
    end

    def construct_result(call, env, type, variant)
      reject(call, "#{variant} requires one value and no block") unless args(call).one? && !call.block
      reject(call, "#{variant} needs a returns Result.of(T, E) declaration or a typed Result.of(T, E).#{variant.downcase} constructor") unless type
      payload_type, payload = owned(args(call).first, env)
      expected = type[variant == "Ok" ? 1 : 2]
      fill_hash_type(payload_type, expected)
      type_mismatch(args(call).first, expected, payload_type, context: "#{variant} payload") unless expected == payload_type
      [type, "#{variant}::<#{rust_type(type[1])}, #{rust_type(type[2])}>(#{payload})"]
    end

    def result_expr(call, env)
      if !call.receiver && %i[Ok Err].include?(call.name)
        return construct_result(call, env, @declared_result, call.name.to_s)
      end
      if result_type_declaration?(call.receiver) && %i[ok err].include?(call.name)
        return construct_result(call, env, declared_result_type(call.receiver), call.name == :ok ? "Ok" : "Err")
      end
      if call.name == :read_result && call.receiver.is_a?(Prism::ConstantReadNode) && call.receiver.name == :File
        reject(call, "File.read_result requires one String path and no block") unless args(call).one? && !call.block
        type, path = borrowing(args(call).first, env)
        type_mismatch(args(call).first, :string, type, context: "file path") unless type == :string
        return [[:result, :string, :io_error], "std::fs::read_to_string(#{path})"]
      end
      return unless call.receiver && %i[ok? err? value! expect message].include?(call.name)
      type, code = expr(call.receiver, env)
      if type == :io_error && call.name == :message
        reject(call, "IOError#message takes no arguments or block") unless args(call).empty? && !call.block
        return [:string, "(#{code}).to_string()"]
      end
      return unless type.is_a?(Array) && type.first == :result
      reject(call, "Result operations do not take a block") if call.block
      if %i[ok? err?].include?(call.name)
        reject(call, "#{call.name} takes no arguments") unless args(call).empty?
        return [:bool, "(#{code}).is_#{call.name == :ok? ? 'ok' : 'err'}()"]
      end
      if call.name == :value!
        reject(call, "value! requires a helper declared with returns Result.of(T, E); match the Result at top level instead") unless @declared_result
        reject(call, "value! takes no arguments") unless args(call).empty?
        type_mismatch(call, @declared_result[2], type[2], context: "propagated error; automatic error conversions are not supported") unless @declared_result[2] == type[2]
        consume_local(direct_local_reference(call.receiver), env)
        return [type[1], "(#{code})?"]
      end
      if call.name == :expect
        reject(call, "Result#expect requires one String message") unless args(call).one?
        consume_local(direct_local_reference(call.receiver), env)
        message_type, message = owned(args(call).first, env)
        type_mismatch(args(call).first, :string, message_type, context: "expect message") unless message_type == :string
        return [type[1], "{ let r2r_expect_result = #{code}; let r2r_expect_message = #{message}; r2r_expect_result.expect(&r2r_expect_message) }"]
      end
      nil
    end

    def result_match(node, env, value: true)
      reject(node, "case/in requires a subject") unless node.predicate
      type, subject, shared = pattern_subject(node.predicate, env)
      return collection_match(node, env, type, subject, shared, value: value) unless type.is_a?(Array) && type.first == :result
      exhaustive_result_match(node, env, type, subject)
    end

    def exhaustive_result_match(node, env, type, value)
      reject(node, "Result matching requires exactly Ok(value) and Err(error), with no else") unless node.conditions.size == 2 && !node.else_clause
      variants = []
      arms = node.conditions.map do |condition|
        variant, payload = result_pattern(condition)
        reject(condition.pattern, "duplicate #{variant} arm; match both Ok and Err") if variants.include?(variant)
        variants << variant
        compile_result_arm(condition, variant, payload, type, env)
      end
      types, code, branches = arms.transpose
      reject(node, "Result match arms must return the same type") unless types.compact.uniq.size <= 1
      merge_owned_moves(env, *branches)
      result_type = types.compact.first || @app_active_return
      reject(node, "cannot infer Result match value") unless result_type
      [result_type, "match #{value} {\n#{code.join(",\n")}\n}"]
    end

    def result_pattern(condition)
      pattern = condition.pattern
      unless pattern.is_a?(Prism::ArrayPatternNode) && pattern.constant.is_a?(Prism::ConstantReadNode) &&
          %i[Ok Err].include?(pattern.constant.name) && pattern.requireds.one? && !pattern.rest && pattern.posts.empty? &&
          pattern.requireds.first.is_a?(Prism::LocalVariableTargetNode)
        reject(condition, "expected in Ok(value) or in Err(error) with one named payload")
      end
      [pattern.constant.name, pattern.requireds.first]
    end

    def compile_result_arm(condition, variant, payload, type, env)
      reject(payload, "use a named Result payload; _ is reserved for the REPL result") if payload.name == :_
      payload_type = type[variant == :Ok ? 1 : 2]
      binding = affine_type?(payload_type) ? fresh_owned_name("r2r_payload") : var(payload.name)
      inner = env.merge(payload.name => (affine_type?(payload_type) ? [:owned, payload_type, binding] : payload_type))
      result_type, code = with_result_control { app_branch_value(condition.statements, inner, condition) }
      mutable = payload_type == :string && condition.statements.body.any? { |part| local_reassigned?(part, payload.name) }
      arm = "#{variant}(#{mutable ? 'mut ' : ''}#{binding}) => {\n#{app_indent(code)}\n}"
      [result_type, arm, inner]
    end
  end
end
