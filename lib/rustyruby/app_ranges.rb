module RustyRuby
  module AppRanges
    METHODS = %i[map select filter reject find detect sum count each_with_index step].freeze

    def range_expr(call, env)
      return unless call.receiver && METHODS.include?(call.name)
      type, = expr(call.receiver, env)
      type = type.last if type.is_a?(Array) && type.first == :ref
      return unless type.is_a?(Array) && type.first == :range
      _, source = owned(call.receiver, env)
      case call.name
      when :sum then range_sum(call, env, source, type)
      when :count then range_count(call, env, source, type)
      when :each_with_index, :step then range_iteration(call, env, source, type)
      else range_transform(call, env, source)
      end
    end

    private

    def range_sum(call, env, source, type)
      reject(call, "Range#sum accepts zero or one Integer initializer and no block") if call.block || args(call).size > 1
      initial = '0_i64'
      if args(call).one?
        initial_type, initial = owned(args(call).first, env)
        type_mismatch(args(call).first, :int, initial_type, context: 'Range#sum initializer') unless initial_type == :int
      end
      size = range_size_expression(type)
      total = 'r2r_initial as i128 + r2r_size * (r2r_start as i128 * 2 + r2r_size - 1) / 2'
      result = checked_runtime_value(call, "i64::try_from(#{total}).ok()", 'range sum outside i64 range')
      [:int, "{ let r2r_range = #{source}; let r2r_initial = #{initial}; let r2r_start = #{range_bound(type, :start)}; let r2r_end = #{range_bound(type, :end)}; let r2r_size: i128 = #{size}; #{result} }"]
    end

    def range_size_expression(type)
      offset = type.last == :inclusive ? ' + 1' : ''
      "(r2r_end as i128 - r2r_start as i128#{offset}).max(0)"
    end

    def range_bound(type, side)
      type.last == :inclusive ? "*r2r_range.#{side}()" : "r2r_range.#{side}"
    end

    def range_count(call, env, source, type)
      reject(call, 'Range#count takes no item or pattern argument') unless args(call).empty?
      if !call.block
        size = range_size_expression(type)
        result = checked_runtime_value(call, 'i64::try_from(r2r_size).ok()', 'range count outside i64 range')
        return [:int, "{ let r2r_range = #{source}; let r2r_start = #{range_bound(type, :start)}; let r2r_end = #{range_bound(type, :end)}; let r2r_size: i128 = #{size}; #{result} }"]
      end
      predicate = range_boolean_block(call, env)
      increment = checked_runtime_value(call, 'r2r_count.checked_add(1)', 'range count outside i64 range')
      [:int, "{ let r2r_range = #{source}; let mut r2r_count = 0_i64; for r2r_item in r2r_range.clone() { #{predicate} if r2r_match { r2r_count = #{increment}; } } r2r_count }"]
    end

    def range_transform(call, env, source)
      reject(call, "#{call.name} takes no arguments") unless args(call).empty?
      if call.name == :map
        reject(call, 'map requires a block') unless call.block
        if symbol_block?(call)
          item_type, value = symbol_block_value(call, env, :int, binding_type: :int)
          binding = 'let v_r2r_symbol_item = r2r_item;'
        else
          names, body = block_parts(call, 1)
          reject(call.block, 'Range#map block must contain one expression') unless body.one?
          inner = env.merge(names.first => :int)
          item_type, value = result_iteration(call, env, inner, callback: true) { owned(body.first, inner) }
          binding = "let mut #{var(names.first)} = r2r_item;"
        end
        reject(call.block, 'Results and native errors cannot be collected into Arrays') if affine_type?(item_type)
        code = "{ let r2r_range = #{source}; let mut r2r_output = Vec::new(); for r2r_item in r2r_range.clone() { #{binding} r2r_output.push(#{value}); } r2r_output }"
        return [[:vec, item_type], code]
      end
      predicate = range_boolean_block(call, env)
      selected = %i[select filter reject].include?(call.name)
      matched = call.name == :reject ? '!r2r_match' : 'r2r_match'
      if selected
        code = "{ let r2r_range = #{source}; let mut r2r_output = Vec::new(); for r2r_item in r2r_range.clone() { #{predicate} if #{matched} { r2r_output.push(r2r_item); } } r2r_output }"
        [[:vec, :int], code]
      else
        code = "{ let r2r_range = #{source}; let mut r2r_found = None; for r2r_item in r2r_range.clone() { #{predicate} if r2r_match { r2r_found = Some(r2r_item); break; } } r2r_found }"
        [[:option, :int], code]
      end
    end

    def range_boolean_block(call, env)
      reject(call, "#{call.name} requires a block") unless call.block
      if call.block.is_a?(Prism::BlockArgumentNode)
        result, predicate = symbol_block_value(call, env, :int, binding_type: :int)
        type_mismatch(call.block, :bool, result, context: "Range##{call.name} predicate") unless result == :bool
        return "let v_r2r_symbol_item = r2r_item; let r2r_match = #{predicate};"
      end
      names, body = block_parts(call, 1)
      reject(call.block, "#{call.name} block must contain one Boolean expression") unless body.one?
      inner = env.merge(names.first => :int)
      result_type, value = result_iteration(call, env, inner, callback: true) { owned(body.first, inner) }
      type_mismatch(body.first, :bool, result_type, context: "Range##{call.name} predicate") unless result_type == :bool
      "let mut #{var(names.first)} = r2r_item; let r2r_match = #{value};"
    end

    def range_iteration(call, env, source, type)
      required = call.name == :step ? 1 : 0
      reject(call, "#{call.name} requires #{required} Integer argument#{required == 1 ? '' : 's'}") unless args(call).size == required
      names, body = iteration_parameters(call, call.name == :step ? 1 : 2)
      reject(call.block, "#{call.name} requires #{call.name == :step ? 1 : 2} block parameters") unless names.size == (call.name == :step ? 1 : 2)
      return range_step(call, env, source, type, names, body) if call.name == :step
      inner = env.merge(names[0] => :int, names[1] => :int)
      compiled = result_iteration(call, env, inner) { iteration_body(body, inner) }
      index = checked_runtime_value(call, 'r2r_index', 'range index outside i64 range')
      code = "{ let r2r_range = #{source}; let mut r2r_index = Some(0_i64); for r2r_item in r2r_range.clone() { let r2r_current = #{index}; r2r_index = r2r_current.checked_add(1); let mut #{var(names[0])} = r2r_item; let mut #{var(names[1])} = r2r_current; #{compiled} } r2r_range }"
      [type, code]
    end

    def range_step(call, env, source, type, names, body)
      step_type, step = owned(args(call).first, env)
      type_mismatch(args(call).first, :int, step_type, context: 'Range#step size') unless step_type == :int
      inner = env.merge(names.first => :int)
      compiled = result_iteration(call, env, inner) { iteration_body(body, inner) }
      nonzero = checked_runtime_value(call, 'std::num::NonZeroI64::new(r2r_step)', 'step cannot be zero')
      comparison = type.last == :inclusive ? 'r2r_item <= r2r_end' : 'r2r_item < r2r_end'
      reverse = type.last == :inclusive ? 'r2r_item >= r2r_end' : 'r2r_item > r2r_end'
      code = "{ let r2r_range = #{source}; let r2r_step = #{step}; let _ = #{nonzero}; let r2r_end = #{range_bound(type, :end)}; let mut r2r_next = Some(#{range_bound(type, :start)}); loop { let Some(r2r_item) = r2r_next else { break; }; if !(if r2r_step > 0 { #{comparison} } else { #{reverse} }) { break; } r2r_next = r2r_item.checked_add(r2r_step); let mut #{var(names.first)} = r2r_item; #{compiled} } r2r_range }"
      [type, code]
    end
  end
end
