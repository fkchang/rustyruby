module RustyRuby
  module AppAccumulators
    METHODS = %i[reduce inject tally partition each_with_object].freeze

    def accumulator_expr(call, env)
      return unless call.receiver && METHODS.include?(call.name)
      if call.name == :tally && call.receiver.is_a?(Prism::LocalVariableReadNode) && env[call.receiver.name] == :borrowed_fields
        return local_tally(call, var(call.receiver.name))
      end
      type, source = owned(call.receiver, env)
      require_present(call.receiver, type, call.name)
      reject(call.receiver, "#{call.name} requires a typed Array") unless type.is_a?(Array) && type.first == :vec && type.last
      case call.name
      when :reduce, :inject then array_reduce(call, env, type, source)
      when :tally then array_tally(call, type, source)
      when :partition then array_partition(call, env, type, source)
      when :each_with_object then array_each_with_object(call, env, type, source)
      end
    end

    private

    def array_reduce(call, env, type, source)
      reject(call, "#{call.name} requires one initial value and a two-parameter block") unless args(call).one?
      reject(call, "#{call.name} requires a block") unless call.block
      initial_type, initial = owned(args(call).first, env)
      reject(args(call).first, "#{call.name} initializer must be a supported scalar") unless %i[int float string bool].include?(initial_type)
      names, body = block_parts(call, 2)
      reject(call.block, "#{call.name} block must contain one result expression") unless body.one?
      inner = env.merge(names[0] => initial_type, names[1] => [:ref, type.last])
      result_type, value = result_iteration(call, env, inner, callback: true) { owned(body.first, inner) }
      type_mismatch(body.first, initial_type, result_type, context: "#{call.name} block result") unless result_type == initial_type
      code = "{ let r2r_values = #{source}; let mut r2r_total = #{initial}; for r2r_item in r2r_values.iter() { let mut #{var(names[0])} = r2r_total; let #{var(names[1])} = r2r_item; r2r_total = #{value}; } r2r_total }"
      [initial_type, code]
    end

    def array_tally(call, type, source)
      reject(call, "tally takes no arguments or block") unless args(call).empty? && !call.block
      reject(call.receiver, "tally supports Array<Integer>, Array<String>, or Array<Symbol>") unless %i[int string symbol].include?(type.last)
      @runtime[:hash] = AppHashes::HASH_RUNTIME
      result = [:hash, type.last, :int, false]
      increment = checked_runtime_value(call, 'r2r_count.checked_add(1)', 'tally count outside i64 range')
      [result, "{ let r2r_values = #{source}; let r2r_counts = R2rHash::new(None); for r2r_item in r2r_values.iter() { let r2r_count: i64 = r2r_counts.get(r2r_item).unwrap_or(0); r2r_counts.set(r2r_item.clone(), #{increment}); } r2r_counts }"]
    end

    def array_partition(call, env, type, source)
      reject(call, "partition takes no arguments") unless args(call).empty?
      reject(call, "partition requires a block") unless call.block
      if symbol_block?(call)
        result_type, predicate = symbol_block_value(call, env, type.last)
        type_mismatch(call.block, :bool, result_type, context: 'partition predicate') unless result_type == :bool
        binding = 'let v_r2r_symbol_item = &r2r_item;'
      else
        names, body = block_parts(call, 1)
        reject(call.block, "partition block must contain one Boolean expression") unless body.one?
        inner = env.merge(names.first => [:ref, type.last])
        result_type, predicate = result_iteration(call, env, inner, callback: true) { owned(body.first, inner) }
        type_mismatch(body.first, :bool, result_type, context: 'partition predicate') unless result_type == :bool
        binding = "let #{var(names.first)} = &r2r_item;"
      end
      result = [:vec, type]
      code = "{ let r2r_values = #{source}; let mut r2r_yes = Vec::new(); let mut r2r_no = Vec::new(); for r2r_item in r2r_values.into_iter() { #{binding} if #{predicate} { r2r_yes.push(r2r_item); } else { r2r_no.push(r2r_item); } } vec![r2r_yes, r2r_no] }"
      [result, code]
    end

    def array_each_with_object(call, env, type, source)
      reject(call, "each_with_object requires one initializer") unless args(call).one?
      reject(call, "each_with_object requires a block") unless call.block
      initial_node = args(call).first
      array_builder = initial_node.is_a?(Prism::ArrayNode) && initial_node.elements.empty?
      initial_type, initial = owned(initial_node, env)
      hash_builder = initial_type.is_a?(Array) && initial_type.first == :hash &&
        ((initial_node.is_a?(Prism::HashNode) && initial_node.elements.empty?) || initial_node.is_a?(Prism::LocalVariableReadNode))
      reject(initial_node, "each_with_object supports an empty Array, empty Hash, or existing typed Hash initializer") unless array_builder || hash_builder
      names, body = block_parts(call, 2)
      reject(call.block, "each_with_object cannot rebind its accumulator parameter") if body.any? { |part| accumulator_rebinding?(part, names[1]) }
      accumulator = array_builder ? [:shared, initial_type] : initial_type
      inner = env.merge(names[0] => [:ref, type.last], names[1] => accumulator)
      compiled = result_iteration(call, env, inner) { iteration_body(body, inner) }
      result = array_builder ? accumulator.last : accumulator
      reject(call.block, "cannot infer each_with_object accumulator element types") if result[1].nil? || (hash_builder && result[2].nil?)
      @runtime[:hash] = AppHashes::HASH_RUNTIME if hash_builder
      setup = array_builder ? "std::rc::Rc::new(std::cell::RefCell::new(#{initial}))" : initial
      finish = array_builder ? "let r2r_result = #{var(names[1])}.borrow().to_vec(); r2r_result" : var(names[1]).to_s
      code = "{ let r2r_values = #{source}; let #{var(names[1])} = #{setup}; for r2r_item in r2r_values.iter() { let #{var(names[0])} = r2r_item; #{compiled} } #{finish} }"
      [result, code]
    end

    def accumulator_rebinding?(node, name)
      return true if (node.is_a?(Prism::LocalVariableWriteNode) || node.is_a?(Prism::LocalVariableOperatorWriteNode)) && node.name == name
      node.compact_child_nodes.any? { |child| accumulator_rebinding?(child, name) }
    end
  end
end
