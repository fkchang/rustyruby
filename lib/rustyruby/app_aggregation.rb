module RustyRuby
  module AppAggregation
    AGGREGATES = %i[sum count any? all? none?].freeze
    INTEGER_PREDICATES = %i[even? odd? zero? positive?].freeze
    INTEGER_PREDICATE_COMPARISONS = {even?: "% 2 == 0", odd?: "% 2 != 0", zero?: "== 0", positive?: "> 0"}.freeze

    def aggregation_expr(call, env)
      return unless call.receiver
      return integer_predicate(call, env) if INTEGER_PREDICATES.include?(call.name)
      return unless AGGREGATES.include?(call.name)
      if call.name == :count && !call.block && args(call).empty? && call.receiver.is_a?(Prism::ArrayNode) && call.receiver.elements.empty?
        return [:int, "0_i64"]
      end
      type, = expr(call.receiver, env)
      base = type.is_a?(Array) && type.first == :ref ? type.last : type
      require_present(call.receiver, base, call.name)
      return collection_sum(call, env, base) if call.name == :sum && enumerator_type?(base)
      reject(call.receiver, "#{call.name} currently requires an Array") unless base.is_a?(Array) && base.first == :vec
      return collection_sum(call, env, base) if call.name == :sum
      reject(call, "#{call.name} takes no item or pattern argument; use a Boolean block") unless args(call).empty?
      if call.name == :count && !call.block
        reject(call.receiver, "count on an untyped empty local needs an inferred element type") unless base[1]
        _, borrowed = borrowing(call.receiver, env)
        return [:int, checked_runtime_value(call, "i64::try_from((#{borrowed}).len()).ok()", "array count outside i64 range")]
      end
      base[1] = :bool if base[1].nil? && !call.block
      reject(call.receiver, "predicate blocks require an inferred Array element type") unless base[1]
      unless call.block
        type_mismatch(call.receiver, [:vec, :bool], base, context: "blockless #{call.name} receiver") unless base[1] == :bool
        _, borrowed = borrowing(call.receiver, env)
        operation = call.name == :any? ? "any" : "all"
        predicate = call.name == :none? ? "!*value" : "*value"
        return [:bool, "{ let r2r_values: &[bool] = #{borrowed}; r2r_values.iter().#{operation}(|value| #{predicate}) }"]
      end
      array_predicate(call, env, base)
    end

    def integer_predicate(call, env)
      reject(call, "#{call.name} takes no arguments or block") unless args(call).empty? && !call.block
      type, receiver = owned(call.receiver, env)
      require_present(call.receiver, type, call.name)
      type_mismatch(call.receiver, :int, type, context: "#{call.name} receiver") unless type == :int
      comparison = INTEGER_PREDICATE_COMPARISONS.fetch(call.name)
      [:bool, "((#{receiver}) #{comparison})"]
    end

    def aggregate_receiver(call, env, base)
      handle = block_chain_handle(call.receiver, env) || shared_expression(call.receiver, env)
      if handle
        ["let r2r_list = #{handle.last};", true]
      else
        _, code = borrowing(call.receiver, env)
        ["let r2r_list: &[#{rust_type(base[1])}] = #{code};", false]
      end
    end

    def collection_sum(call, env, base)
      reject(call, "sum accepts zero or one numeric initializer") unless args(call).size <= 1
      initial_type, initial = array_sum_initializer(call, env)
      if call.block && empty_array_literal?(call.receiver)
        check_unvisited_array_block(call)
        return [initial_type || :int, initial || "0_i64"]
      end
      return pipeline_sum(call, env, base, initial_type, initial) if call.block || enumerator_type?(base)
      base[1] ||= initial_type || :int
      reject(call.receiver, "sum requires an Array<Integer> or Array<Float>") unless %i[int float].include?(base[1])
      result_type, initial = array_sum_type(base[1], initial_type, initial)
      setup, shared = aggregate_receiver(call, env, base)
      source = shared ? "&*r2r_list.borrow()" : "r2r_list"
      add = array_sum_addition(call, result_type, base[1], '*r2r_item')
      [result_type, "{ #{setup} let mut r2r_total: #{rust_type(result_type)} = #{initial}; let r2r_values: &[#{rust_type(base[1])}] = #{source}; for r2r_item in r2r_values.iter() { r2r_total = #{add}; } r2r_total }"]
    end

    def array_sum_initializer(call, env)
      node = args(call).first
      return [nil, nil] unless node
      type, value = owned(node, env)
      require_present(node, type, "sum initializer")
      unless %i[int float].include?(type)
        reject(node, "sum initializer must be Integer or Float, received #{type_name(type)}", kind: :type_mismatch)
      end
      [type, value]
    end

    def array_sum_type(item, initial_type, initial)
      return [:int, initial || "0_i64"] unless item == :float || initial_type == :float
      initial = "(#{initial}) as f64" if initial_type == :int
      [:float, initial || "0.0_f64"]
    end

    def array_sum_addition(call, total_type, item, value)
      if total_type == :int
        return checked_runtime_value(call, "r2r_total.checked_add(#{value})", "integer sum outside i64 range")
      end
      value = "(#{value} as f64)" if item == :int
      "r2r_total + #{value}"
    end

    def pipeline_sum(call, env, type, initial_type, initial)
      require_pipeline_receiver(call, type)
      member = pipeline_member(type)
      if call.block
        item, value, binding = pipeline_block(call, env, member)
        unless %i[int float].include?(item)
          reject(call.block, "sum block must return Integer or Float, received #{type_name(item)}", kind: :type_mismatch)
        end
      else
        reject(call.receiver, "sum requires an Enumerator yielding Integer or Float without a block") unless %i[int float].include?(member)
        item, value, binding = member, 'r2r_item', ''
      end
      result, initial = array_sum_type(item, initial_type, initial)
      before = "let mut r2r_total: #{rust_type(result)} = #{initial};"
      add = array_sum_addition(call, result, item, 'r2r_value')
      body = "#{binding} let r2r_value = { #{value} }; r2r_total = #{add};"
      [result, pipeline_loop(call, env, type, before, body, 'r2r_total')]
    end

    def check_predicate_control(node)
      if [Prism::ReturnNode, Prism::NextNode, Prism::BreakNode].any? { |kind| node.is_a?(kind) }
        reject(node, "predicate blocks must produce Boolean values; return/next/break are not supported here")
      end
      node.compact_child_nodes.each { |child| check_predicate_control(child) }
    end

    def compile_array_predicate(call, env, base)
      if symbol_block?(call)
        result, predicate = symbol_block_value(call, env, base[1], binding_type: base[1])
        type_mismatch(call.block, :bool, result, context: "#{call.name} predicate") unless result == :bool
        return ['let v_r2r_symbol_item = r2r_item;', predicate]
      end
      binding = ""
      names, body = iteration_parameters(call, 1)
      reject(call.block, "predicate block must return Boolean") if body.empty?
      check_predicate_control(call.block)
      inner = env.dup
      if names.first
        nested_array = base[1].is_a?(Array) && base[1].first == :vec
        inner[names.first] = nested_array ? [:ref, base[1]] : base[1]
        binding = "let mut #{var(names.first)} = #{nested_array ? '&r2r_item' : 'r2r_item'};"
      end
      result, predicate = result_iteration(call, env, inner, callback: true) { app_branch_value(call.block.body, inner, call) }
      type_mismatch(call.block, :bool, result, context: "#{call.name} predicate") unless result == :bool
      [binding, predicate]
    end

    def array_predicate(call, env, base)
      setup, shared = aggregate_receiver(call, env, base)
      binding, predicate = compile_array_predicate(call, env, base)
      initial = call.name == :count ? "0_i64" : (call.name == :any? ? "false" : "true")
      action = case call.name
      when :count
        "if r2r_matches { r2r_answer = #{checked_runtime_value(call, 'r2r_answer.checked_add(1)', 'array count outside i64 range')}; }"
      when :all? then "if !r2r_matches { r2r_answer = false; break; }"
      when :any? then "if r2r_matches { r2r_answer = true; break; }"
      when :none? then "if r2r_matches { r2r_answer = false; break; }"
      end
      lookup = shared ? "r2r_list.borrow().get(r2r_index).cloned()" : "r2r_list.get(r2r_index).cloned()"
      advance = checked_runtime_value(call, "r2r_index.checked_add(1)", "iteration index overflow")
      [call.name == :count ? :int : :bool, <<~RUST.strip]
        {
          #{setup}
          let mut r2r_answer = #{initial};
          let mut r2r_index: usize = 0;
          loop {
              let r2r_next = { #{lookup} };
              let Some(r2r_item) = r2r_next else { break; };
              r2r_index = #{advance};
              #{binding}
              let r2r_matches = { #{predicate} };
              #{action}
          }
          r2r_answer
        }
      RUST
    end
  end
end
