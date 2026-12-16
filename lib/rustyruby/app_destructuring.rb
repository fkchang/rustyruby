module RustyRuby
  module AppDestructuring
    DestructureLiteral = Struct.new(:elements, :origin)
    DestructureValue = Struct.new(:type, :code, :origin, :borrowed_array)

    def self.local_targets(node)
      case node
      when Prism::MultiWriteNode, Prism::MultiTargetNode
        (node.lefts + [node.rest] + node.rights).flat_map { |target| local_targets(target) }
      when Prism::SplatNode then local_targets(node.expression)
      when Prism::LocalVariableTargetNode then [node]
      else []
      end
    end

    def collect_destructure_aliases(node, names)
      @shared_candidates[node] = names
      AppDestructuring.local_targets(node).each { |target| names.add(target.name) }
      collect_destructure_sources(node.value, names)
    end

    def destructure_statement(node, env)
      validate_destructure_targets(node)
      lines = []
      writes = []
      value = capture_destructure_value(node.value, env, lines)
      split_destructure_value(node, value, lines, writes)
      writes.each do |target, input|
        next if @persistent_locals && target.name == :_
        lines << bind_destructure_target(node, target, input, env)
      end
      lines.join("\n")
    end

    private

    def collect_destructure_sources(node, names)
      node = block_chain_part(node)
      if node.is_a?(Prism::ArrayNode)
        node.elements.each { |element| collect_destructure_sources(element, names) }
      elsif (reference = direct_local_reference(node))
        names.add(reference.name)
      end
    end

    def validate_destructure_targets(pattern)
      (pattern.lefts + [destructure_rest(pattern)].compact + pattern.rights).each do |target|
        case target
        when Prism::MultiTargetNode then validate_destructure_targets(target)
        when Prism::LocalVariableTargetNode then next
        else reject(target, "multiple assignment supports only local variable targets")
        end
      end
    end

    def destructure_rest(pattern)
      pattern.rest.expression if pattern.rest.is_a?(Prism::SplatNode)
    end

    # Keep literal elements separately so a heterogeneous RHS can bind typed
    # locals. Evaluate each expression before emitting any writes to the LHS.
    def capture_destructure_value(node, env, lines)
      node = block_chain_part(node)
      if node.is_a?(Prism::ArrayNode)
        elements = node.elements.map { |element| capture_destructure_value(element, env, lines) }
        return DestructureLiteral.new(elements, node)
      end
      reject(node, "right-hand splats in multiple assignment are unsupported") if node.is_a?(Prism::SplatNode)
      type, code = block_chain_handle(node, env) || owned(node, env)
      reject(node, "multiple assignment of owned Results and native errors is unsupported", kind: :ownership) if affine_type?(type)
      value = stage_destructure_value(type, code, node, lines)
      reference = direct_local_reference(node)
      value.borrowed_array = array_type?(type) && reference && env[reference.name] == [:ref, type]
      value
    end

    def stage_destructure_value(type, code, origin, lines)
      temporary = fresh_owned_name("r2r_destructure")
      lines << "let #{temporary} = #{code};"
      DestructureValue.new(type, temporary, origin)
    end

    def split_destructure_value(pattern, input, lines, writes)
      if input.is_a?(DestructureLiteral)
        split_destructure_literal(pattern, input, lines, writes)
      elsif (array = destructure_array_source(pattern, input))
        split_destructure_array(pattern, array, lines, writes)
      else
        type = optional_value?(input.type) ? input.type.last : input.type
        if type.is_a?(Array) && type.first == :pair
          reject(input.origin, "multiple assignment cannot destructure a typed pair")
        end
        if object_type?(type) && @objects.fetch(type.last)[:methods].key?(:to_ary)
          reject(input.origin, "multiple assignment cannot call a custom to_ary method")
        end
        split_destructure_literal(pattern, DestructureLiteral.new([input], input.origin), lines, writes)
      end
    end

    def split_destructure_literal(pattern, input, lines, writes)
      head_count = pattern.lefts.size
      rest_count = [input.elements.size - head_count - pattern.rights.size, 0].max
      pattern.lefts.each_with_index do |target, index|
        queue_destructure_write(target, input.elements[index] || missing_destructure_value(input.origin), lines, writes)
      end
      if (rest = destructure_rest(pattern))
        slice = input.elements.drop(head_count).take(rest_count)
        queue_destructure_write(rest, DestructureLiteral.new(slice, input.origin), lines, writes)
      end
      pattern.rights.each_with_index do |target, index|
        item = input.elements[head_count + rest_count + index] || missing_destructure_value(input.origin)
        queue_destructure_write(target, item, lines, writes)
      end
    end

    def destructure_array_source(pattern, input)
      type, code = input.type, input.code
      if type.is_a?(Array) && type.first == :shared && array_type?(type.last)
        return DestructureValue.new(type.last, "(*(#{code}).borrow()).clone()", input.origin)
      end
      return input if array_type?(type)
      return unless optional_value?(type) && array_type?(type.last)

      # When a missing nested entry is destructured, Ruby treats its nil as one
      # item. This is observable in a rest-only pattern.
      if pattern.lefts.empty? && pattern.rights.empty? && destructure_rest(pattern)
        item = type.last.last
        unless item == :nil || optional_value?(item)
          type = [:option, [:vec, [:option, item]]]
          code = "(#{code}).map(|items| items.into_iter().map(Some).collect())"
        end
        nil_item = type.last.last == :nil ? "()" : "None"
        return DestructureValue.new(type.last, "(#{code}).unwrap_or_else(|| vec![#{nil_item}])", input.origin)
      end
      DestructureValue.new(type.last, "(#{code}).unwrap_or_default()", input.origin)
    end

    def split_destructure_array(pattern, input, lines, writes)
      item_type = input.type.last
      reject(input.origin, "multiple assignment requires an Array with a known element type") unless item_type
      iterator = fresh_owned_name("r2r_destructure_items")
      lines << "let mut #{iterator} = (#{input.code}).into_iter();"
      pattern.lefts.each { |target| queue_destructure_item(target, input, iterator, lines, writes) }
      rest = destructure_rest(pattern)
      if rest || !pattern.rights.empty?
        middle = fresh_owned_name("r2r_destructure_middle")
        lines << "let #{middle} = #{iterator}.len().saturating_sub(#{pattern.rights.size});"
        if rest
          code = "#{iterator}.by_ref().take(#{middle}).collect::<Vec<_>>()"
          slice = stage_destructure_value(input.type, code, input.origin, lines)
          queue_destructure_write(rest, slice, lines, writes)
        else
          lines << "let mut #{iterator} = #{iterator}.skip(#{middle});"
        end
      end
      pattern.rights.each { |target| queue_destructure_item(target, input, iterator, lines, writes) }
    end

    def queue_destructure_item(target, input, iterator, lines, writes)
      type, code = collection_lookup(input.type.last, "#{iterator}.next()")
      item = stage_destructure_value(type, code, input.origin, lines)
      queue_destructure_write(target, item, lines, writes)
    end

    def missing_destructure_value(origin)
      DestructureValue.new(:nil, "()", origin)
    end

    def queue_destructure_write(target, input, lines, writes)
      if target.is_a?(Prism::MultiTargetNode)
        split_destructure_value(target, input, lines, writes)
      else
        writes << [target, input]
      end
    end

    def materialize_destructure_literal(input, expected = nil)
      elements = input.elements.map do |element|
        element.is_a?(DestructureLiteral) ? materialize_destructure_literal(element) : element
      end
      if elements.empty?
        item = expected.last if array_type?(expected)
        item ||= :nil
        return DestructureValue.new([:vec, item], "Vec::<#{rust_type(item)}>::new()", input.origin)
      end
      item = collection_element_type(elements.map(&:type))
      values = elements.map do |element|
        if element.type.is_a?(Array) && element.type.first == :shared
          reject(element.origin, "multiple assignment cannot store a shared collection inside a new Array")
        end
        collection_element(element.origin, item, element.type, element.code, context: "multiple assignment Array element")
      end
      DestructureValue.new([:vec, item], "vec![#{values.join(', ')}]", input.origin)
    end

    def bind_destructure_target(node, target, input, env)
      previous = env[target.name]
      previous_value = previous.is_a?(Array) && previous.first == :shared ? previous.last : previous
      input = materialize_destructure_literal(input, previous_value) if input.is_a?(DestructureLiteral)
      type, code = input.type, input.code
      if input.borrowed_array
        reject(target, "multiple assignment cannot create an alias for a borrowed Array parameter")
      end
      shareable = array_type?(type) || (@persistent_locals && type.is_a?(Array) && type.first == :hash)
      if shareable && @shared_candidates[node]&.include?(target.name)
        code = "std::rc::Rc::new(std::cell::RefCell::new(#{code}))"
        type = [:shared, type]
      end
      if previous && previous != type
        code = collection_element(target, previous, type, code, context: "local #{target.name}")
        type = previous
      end
      declaration = env.key?(target.name) ? "" : "let mut "
      env[target.name] = type
      "#{declaration}#{var(target.name)} = #{code};"
    end
  end
end
