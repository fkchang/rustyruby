module RustyRuby
  module AppArrayMutations
    ARRAY_RECEIVER_MUTATIONS = %i[<< push unshift clear].freeze
    ARRAY_MUTATIONS = (ARRAY_RECEIVER_MUTATIONS + %i[pop shift delete delete_at []=]).freeze
    ARRAY_ELEMENT_EQUALITY = %i[nil bool int u64 float string symbol].freeze

    def array_mutation_call(node)
      node = block_chain_part(node)
      node if node.is_a?(Prism::CallNode) && node.receiver && !node.safe_navigation? && ARRAY_MUTATIONS.include?(node.name)
    end

    def array_receiver_mutation_call(node)
      call = array_mutation_call(node)
      call if call && ARRAY_RECEIVER_MUTATIONS.include?(call.name)
    end

    def shared_array_mutation(node, env)
      return unless array_receiver_mutation_call(node)
      type, code = raw_expr(node, env)
      [type, code] if type.is_a?(Array) && type.first == :shared && array_type?(type.last)
    end

    def array_mutation_expr(call, env)
      return unless array_mutation_call(call)
      receiver = array_mutation_receiver(call, env)
      return unless receiver
      validate_array_mutation(call)

      type, setup, target = receiver
      if ARRAY_RECEIVER_MUTATIONS.include?(call.name)
        array_mutation_returning_receiver(call, env, type, setup, target)
      elsif call.name == :[]=
        array_index_assignment(call, env, type, setup, target)
      else
        array_removal(call, env, type, setup, target)
      end
    end

    private

    def array_type?(type)
      type.is_a?(Array) && type.first == :vec
    end

    def array_mutation_receiver(call, env)
      reference = direct_local_reference(call.receiver)
      if reference
        type = env[reference.name]
        local = var(reference.name)
        if type.is_a?(Array) && type.first == :shared && array_type?(type.last)
          return [type.last, "let r2r_array = std::rc::Rc::clone(&#{local});", 'r2r_array.borrow_mut()']
        end
        if array_type?(type)
          if args(call).any? { |argument| local_reassigned?(argument, reference.name) }
            reject(call, 'cannot rebind this Array in a mutation argument')
          end
          return [type, nil, "&mut #{local}"]
        end
      end
      if (handle = shared_array_mutation(call.receiver, env) || shared_block_chain(call.receiver, env)) && array_type?(handle.first.last)
        type, value = handle
        return [type.last, "let r2r_array = #{value};", 'r2r_array.borrow_mut()']
      end

      type, value = expr(call.receiver, env)
      if type.is_a?(Array) && %i[ref option].include?(type.first) && array_type?(type.last)
        require_present(call.receiver, type, "Array##{call.name}")
        reject(call.receiver, "Array##{call.name} cannot mutate a borrowed Array")
      end
      return unless array_type?(type)
      receiver = block_chain_part(call.receiver)
      if array_snapshot_receiver?(receiver, env)
        reject(call.receiver, "Array##{call.name} cannot preserve the identity of this Array receiver")
      end
      if receiver.is_a?(Prism::ArrayNode) && receiver.elements.empty? && !ARRAY_RECEIVER_MUTATIONS.include?(call.name) && call.name != :[]=
        type, value = [:vec, :nil], 'Vec::<()>::new()'
      end
      [type, "let r2r_array = std::rc::Rc::new(std::cell::RefCell::new(#{value}));", 'r2r_array.borrow_mut()']
    end

    def array_snapshot_receiver?(receiver, env)
      return true if receiver.is_a?(Prism::InstanceVariableReadNode) || AppObjectFields::INSTANCE_WRITES.any? { |kind| receiver.is_a?(kind) }
      return true if receiver.is_a?(Prism::IfNode) || receiver.is_a?(Prism::UnlessNode)
      return false unless receiver.is_a?(Prism::CallNode)
      return true if receiver.attribute_write? || inspection_call(receiver) || iteration_call(receiver)&.name == :each_with_index
      return false if receiver.receiver.is_a?(Prism::ConstantReadNode)
      type = receiver.receiver ? borrowing(receiver.receiver, env).first : env[AppObjectFields::OBJECT_TYPE]
      return false unless object_type?(type)
      klass = @objects.fetch(type.last)
      klass[:methods].key?(receiver.name) || klass[:readers].include?(receiver.name.to_s)
    end

    def validate_array_mutation(call)
      name = call.name
      reject(call, "Array##{name} does not take a block") if call.block && name != :delete
      arguments = args(call)
      case name
      when :clear
        reject(call, 'Array#clear takes no arguments') unless arguments.empty?
      when :pop, :shift
        reject(call, "Array##{name} takes at most one Integer count") if arguments.size > 1
      when :<<, :delete, :delete_at
        reject(call, "Array##{name} requires one argument") unless arguments.one?
      when :[]=
        reject(call, 'Array#[]= requires one Integer index and a value; slice assignment is unsupported') unless arguments.size == 2
      end
    end

    def array_mutation_returning_receiver(call, env, type, setup, target)
      arguments = args(call).map do |argument|
        item, value = array_mutation_item(argument, env, type)
        [argument, item, value]
      end
      type[1] ||= collection_element_type(arguments.map { |_, item, _| item }) unless arguments.empty?
      arguments = arguments.map { |argument, item, value| collection_element(argument, type.last, item, value) }
      operation = if call.name == :clear
        'r2r_items.clear();'
      elsif !arguments.empty?
        call.name == :unshift ? 'r2r_items.splice(..0, r2r_values);' : 'r2r_items.extend(r2r_values);'
      end
      values = "let r2r_values = [#{arguments.join(', ')}];" unless arguments.empty?
      code = "#{values} { let mut r2r_items = #{target}; #{operation} }" if operation
      if setup
        [[:shared, type], "{ #{setup} #{code} r2r_array }"]
      elsif call.equal?(@discarded_expression)
        [:nil, "{ #{code} }"]
      else
        reject(call, "Array##{call.name} requires a shared receiver when its result is used")
      end
    end

    def array_removal(call, env, type, setup, target)
      item = type.last
      reject(call.receiver, "Array##{call.name} requires a typed Array") unless item
      case call.name
      when :delete then array_delete(call, env, item, setup, target)
      when :delete_at
        index = array_integer_argument(args(call).first, env, 'array index')
        position = array_position('r2r_index', 'r2r_items.len()')
        collection_lookup(item, "{ #{setup} let r2r_index = #{index}; let mut r2r_items = #{target}; (#{position}).filter(|&n| n < r2r_items.len()).map(|n| r2r_items.remove(n)) }")
      when :pop, :shift
        return array_removal_count(call, env, type, setup, target) unless args(call).empty?
        operation = call.name == :pop ? 'r2r_items.pop()' : '(!r2r_items.is_empty()).then(|| r2r_items.remove(0))'
        collection_lookup(item, "{ #{setup} let mut r2r_items = #{target}; #{operation} }")
      end
    end

    def array_removal_count(call, env, type, setup, target)
      count = array_integer_argument(args(call).first, env, "Array##{call.name} count")
      checked = checked_runtime_value(call, '(r2r_count >= 0).then_some(r2r_count)', 'negative array size')
      operation = if call.name == :pop
        'let r2r_start = r2r_items.len() - r2r_count; r2r_items.split_off(r2r_start)'
      else
        'r2r_items.drain(..r2r_count).collect::<Vec<_>>()'
      end
      [type, <<~RUST.strip]
        {
          #{setup}
          let r2r_count = #{count};
          let r2r_count = usize::try_from(#{checked}).unwrap_or(usize::MAX);
          let mut r2r_items = #{target};
          let r2r_count = r2r_count.min(r2r_items.len());
          #{operation}
        }
      RUST
    end

    def array_delete(call, env, item, setup, target)
      scalar = optional_value?(item) ? item.last : item
      reject(call, 'Array#delete supports matching scalar elements') unless ARRAY_ELEMENT_EQUALITY.include?(scalar)
      argument = args(call).first
      sought_type, sought = owned(argument, env)
      comparison = if (sought_type == :nil && item != :nil && !optional_value?(item)) ||
          (item == :nil && ARRAY_ELEMENT_EQUALITY.include?(sought_type) && sought_type != :nil)
        'false'
      else
        sought = collection_element(argument, item, sought_type, sought, context: 'Array#delete argument')
        '*r2r_item == r2r_sought'
      end
      deletion = <<~RUST.strip
        {
          #{setup}
          let r2r_sought = #{sought};
          let mut r2r_items = #{target};
          let mut r2r_deleted: Option<#{rust_type(item)}> = None;
          r2r_items.retain(|r2r_item| {
            if #{comparison} {
              r2r_deleted = Some(r2r_item.clone());
              false
            } else {
              true
            }
          });
          r2r_deleted
        }
      RUST
      return collection_lookup(item, deletion) unless call.block

      array_delete_with_fallback(call, env, item, deletion)
    end

    def array_delete_with_fallback(call, env, item, deletion)
      _, body = iteration_parameters(call, 0)
      reject_block_chain_control(call.block, 'Array#delete')
      inner = env.dup
      fallback_type, fallback = with_result_control do
        if body.empty?
          [:nil, '()']
        else
          app_branch_value(call.block.body, inner, call.block)
        end
      end
      merge_owned_moves(env, inner)
      if call.equal?(@discarded_expression)
        return [:nil, "{ if (#{deletion}).is_none() { let _ = { #{fallback} }; } }"]
      end
      result = collection_element_type([item, fallback_type])
      matched = collection_element(call, result, item, 'r2r_deleted', context: 'Array#delete result')
      fallback = collection_element(call.block, result, fallback_type, "{ #{fallback} }", context: 'Array#delete fallback')
      [result, "match #{deletion} { Some(r2r_deleted) => #{matched}, None => #{fallback} }"]
    end

    def array_index_assignment(call, env, type, setup, target)
      index_argument, argument = args(call)
      index = array_integer_argument(index_argument, env, 'array index')
      item, value = array_mutation_item(argument, env, type)
      type[1] ||= item
      stored = collection_element(argument, type.last, item, 'r2r_value.clone()')
      position = array_position('r2r_index', 'r2r_items.len()')
      checked = checked_runtime_value(call, position, 'array index outside checked bounds')
      fill = array_assignment_gap(call, type.last)
      [item, <<~RUST.strip]
        {
          #{setup}
          let r2r_index = #{index};
          let r2r_value = #{value};
          let mut r2r_items = #{target};
          let r2r_position = #{checked};
          if r2r_position < r2r_items.len() {
            r2r_items[r2r_position] = #{stored};
          } else {
            #{fill}
            r2r_items.push(#{stored});
          }
          r2r_value
        }
      RUST
    end

    def array_assignment_gap(call, item)
      gap = 'r2r_position - r2r_items.len()'
      unless item == :nil || optional_value?(item)
        return "if #{gap} != 0 { panic!(\"{}array assignment would leave a nil gap in an Array with non-nil elements\", #{runtime_site(call)}); }"
      end
      capacity = checked_runtime_value(call, 'r2r_gap.checked_add(1).and_then(|extra| r2r_items.try_reserve(extra).ok())', 'array assignment exceeds available capacity')
      filler = item == :nil ? '()' : 'None'
      "let r2r_gap = #{gap}; #{capacity}; r2r_items.resize_with(r2r_position, || #{filler});"
    end

    def array_integer_argument(argument, env, context)
      type, value = owned(argument, env)
      type_mismatch(argument, :int, type, context: context) unless type == :int
      value
    end

    def array_mutation_item(argument, env, type)
      item, value = owned(argument, env)
      reject(argument, 'Results and native errors cannot be stored in arrays yet') if affine_type?(item)
      if type.last.nil? && recursive_array_type?(item, type)
        reject(argument, 'cannot store an Array in itself')
      end
      [item, value]
    end

    def recursive_array_type?(item, type)
      item.equal?(type) || (item.is_a?(Array) && item.any? { |part| recursive_array_type?(part, type) })
    end

    def array_position(index, length)
      "if #{index} >= 0 { usize::try_from(#{index}).ok() } else { usize::try_from(#{index}.unsigned_abs()).ok().and_then(|n| #{length}.checked_sub(n)) }"
    end
  end
end
