module RustyRuby
  module AppPipelines
    PIPELINE_METHODS = %i[flat_map collect_concat min_by max_by group_by].freeze

    private

    def pipeline_expr(call, env)
      return unless call.receiver && PIPELINE_METHODS.include?(call.name)
      reject(call, "#{call.name} takes no arguments") unless args(call).empty?
      reject(call, "#{call.name} requires a block; Enumerator objects are not supported") unless call.block
      if %i[min_by max_by].include?(call.name) && empty_array_literal?(call.receiver)
        check_unvisited_array_block(call)
        return [:nil, "()"]
      end
      type, = borrowing(call.receiver, env)
      require_pipeline_receiver(call, type)

      result, value, binding = pipeline_block(call, env, pipeline_member(type))
      case call.name
      when :flat_map, :collect_concat
        pipeline_flat_map(call, env, type, result, value, binding)
      when :min_by, :max_by
        pipeline_extrema_by(call, env, type, result, value, binding)
      when :group_by
        pipeline_group_by(call, env, type, result, value, binding)
      end
    end

    def require_pipeline_receiver(call, type)
      require_present(call.receiver, type, call.name)
      if enumerator_type?(type)
        reject(call.receiver, "#{call.name} requires an Enumerator yielding one value at a time") unless type[4] == 1
      elsif !fully_typed_array?(type)
        reject(call.receiver, "#{call.name} requires a typed Array or Enumerator")
      end
    end

    def pipeline_member(type)
      enumerator_type?(type) ? type[1] : type.last
    end

    def empty_array_literal?(node)
      node.is_a?(Prism::ArrayNode) && node.elements.empty?
    end

    def check_unvisited_array_block(call)
      if symbol_block?(call)
        reject(call.block, "expected a literal &:method block argument") unless call.block.expression.is_a?(Prism::SymbolNode)
      else
        iteration_parameters(call, 1)
        reject_block_chain_control(call.block, call.name)
      end
    end

    def pipeline_block(call, env, item)
      if symbol_block?(call)
        result, value = symbol_block_value(call, env, item)
        return [result, value, 'let v_r2r_symbol_item = &r2r_item;']
      end

      names, body = iteration_parameters(call, 1)
      reject(call.block, "#{call.name} block must return a value") if body.empty?
      reject_block_chain_control(call.block, call.name)
      inner = env.dup
      binding = ""
      if names.first
        nested_array = array_type?(item)
        inner[names.first] = nested_array ? [:ref, item] : item
        binding = "let mut #{var(names.first)} = #{nested_array ? '&r2r_item' : 'r2r_item.clone()'};"
      end
      result, value = result_iteration(call, env, inner, callback: true) { app_branch_value(call.block.body, inner, call) }
      [result, value, binding]
    end

    def pipeline_loop(call, env, type, before, body, after)
      if enumerator_type?(type)
        _, source = owned(call.receiver, env)
        return "{ let r2r_enum = #{source}; #{before} for r2r_item in r2r_enum.items() { #{body} } #{after} }"
      end
      setup, shared = aggregate_receiver(call, env, type)
      if shared
        advance = checked_runtime_value(call, "r2r_index.checked_add(1)", "iteration index overflow")
        iteration = <<~RUST
          let mut r2r_index: usize = 0;
          loop {
              let r2r_next = { r2r_list.borrow().get(r2r_index).cloned() };
              let Some(r2r_item) = r2r_next else { break; };
              r2r_index = #{advance};
              #{body}
          }
        RUST
      else
        iteration = "for r2r_item in r2r_list.iter().cloned() { #{body} }"
      end
      "{ #{setup} #{before} #{iteration} #{after} }"
    end

    def pipeline_flat_map(call, env, type, result, value, binding)
      array = array_type?(result)
      if affine_type?(result) || (optional_value?(result) && array_type?(result.last))
        reject(call.block, "#{call.name} block must produce values with a single Array element type")
      end
      if array && !fully_typed_array?(result)
        reject(call.block, "cannot infer #{call.name} block Array element type")
      end
      action = array ? 'extend' : 'push'
      body = "#{binding} let r2r_value = { #{value} }; r2r_output.#{action}(r2r_value);"
      code = pipeline_loop(call, env, type, 'let mut r2r_output = Vec::new();', body, 'r2r_output')
      [array ? result : [:vec, result], code]
    end

    def pipeline_extrema_by(call, env, type, key, value, binding)
      unless %i[int float string symbol].include?(key)
        reject(call.block, "#{call.name} key must be an Integer, Float, String, or Symbol")
      end
      value = "({ #{value} }).0" if key == :symbol
      key_type = key == :symbol ? "&'static str" : rust_type(key)
      member = pipeline_member(type)
      before = "let mut r2r_best: Option<(#{key_type}, #{rust_type(member)})> = None;"
      operator = call.name == :min_by ? '<' : '>'
      compare = "r2r_key #{operator} *r2r_best_key"
      if key == :float
        ordering = checked_runtime_value(call, 'r2r_key.partial_cmp(r2r_best_key)', "#{call.name} keys cannot be compared")
        compare = "#{ordering}.#{call.name == :min_by ? 'is_lt' : 'is_gt'}()"
      end
      body = <<~RUST
        #{binding}
        let r2r_key = { #{value} };
        let r2r_replace = match &r2r_best {
            None => true,
            Some((r2r_best_key, _)) => #{compare},
        };
        if r2r_replace { r2r_best = Some((r2r_key, r2r_item)); }
      RUST
      code = pipeline_loop(call, env, type, before, body, 'r2r_best.map(|(_, r2r_item)| r2r_item)')
      collection_lookup(member, code)
    end

    def pipeline_group_by(call, env, type, key, value, binding)
      reject(call.block, 'expected String, Symbol, or Integer group key') unless %i[string symbol int].include?(key)
      @runtime[:hash] = AppHashes::HASH_RUNTIME
      groups = [:hash, key, [:vec, pipeline_member(type)], false]
      before = "let r2r_groups: #{rust_type(groups)} = R2rHash::new(None);"
      body = "#{binding} let r2r_key = { #{value} }; r2r_groups.append(r2r_key, r2r_item);"
      [groups, pipeline_loop(call, env, type, before, body, 'r2r_groups')]
    end
  end
end
