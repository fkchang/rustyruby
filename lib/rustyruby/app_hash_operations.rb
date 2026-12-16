module RustyRuby
  module AppHashOperations
    HASH_OPERATIONS = %i[compact merge slice transform_keys transform_values].freeze

    def hash_operation(call, env, type, source)
      return hash_merge(call, env, type, source) if call.name == :merge
      require_hash_members(call.receiver, type)
      return hash_compact(call, env, type, source) if call.name == :compact
      return hash_slice(call, env, type, source) if call.name == :slice
      hash_transform(call, env, type, source)
    end

    def hash_compact(call, env, type, source)
      reject(call, "compact takes no arguments or block") unless args(call).empty? && !call.block
      return hash_merge(call, env, type, source) unless optional_value?(type[2])
      [[:hash, type[1], type[2].last, false], <<~RUST.strip]
        {
          let result = R2rHash::new(None);
          for (key, value) in (#{source}).iter() {
            if let Some(value) = value { result.set(key, value); }
          }
          result
        }
      RUST
    end

    def require_hash_members(node, type)
      reject(node, "expected a typed Hash; use Hash.of(KeyType, ValueType).new for an empty Hash") unless type[1] && type[2]
    end

    def hash_merge(call, env, type, source, mutate: false)
      inputs = hash_merge_inputs(call, env, type)
      output = type
      unless mutate
        output = type.dup
        output[2] = collection_element_type([type[2], *inputs.map { |_, other, _| other[2] }])
      end
      if type[3] && output[2] != type[2]
        reject(call, "cannot merge optional values into a Hash with a default")
      end
      # Validate the incoming value types even if the block resolves every conflict.
      values = inputs.map do |node, other, _|
        collection_element(node, output[2], other[2], "value", context: "merge value")
      end
      write = call.block ? hash_merge_conflict(call, env, output) : "result.set(key, value);"
      # Evaluate all arguments before copying entries or invoking the block.
      bindings = inputs.each_with_index.map do |(_, other, code), index|
        "let input_#{index}: #{rust_type(other)} = #{code};"
      end
      loops = values.each_with_index.map do |value, index|
        <<~RUST
          for (key, value) in input_#{index}.iter() {
            let value = #{value};
            #{write}
          }
        RUST
      end
      initial = if mutate
        "let result = base;"
      else
        default = type[3] ? "base.default_value()" : "None"
        first = collection_element(call.receiver, output[2], type[2], "value", context: "merge value")
        <<~RUST
          let result: #{rust_type(output)} = R2rHash::new(#{default});
          for (key, value) in base.entries() { result.set(key, #{first}); }
        RUST
      end
      [output, <<~RUST.strip]
        {
          let base: #{'&' unless mutate}#{rust_type(type)} = #{source};
          #{bindings.join("\n")}
          #{initial}
          #{loops.join}
          result
        }
      RUST
    end

    def hash_merge_inputs(call, env, type)
      inputs = args(call).map do |node|
        other, code = hash_input(node, env, type)
        reject(node, "merge expects a Hash") unless other.is_a?(Array) && other.first == :hash
        type[1] ||= other[1]
        type[2] ||= other[2]
        [node, other, code]
      end
      require_hash_members(call.receiver, type)
      inputs.each do |node, other, _|
        other[1] ||= type[1]
        other[2] ||= type[2]
        type_mismatch(node, type[1], other[1], context: "merge key") unless type[1] == other[1]
      end
      inputs
    end

    def hash_input(node, env, type)
      if node.is_a?(Prism::KeywordHashNode) || node.is_a?(Prism::HashNode)
        hash_literal(node, env, value_hint: type[2])
      else
        owned(node, env)
      end
    end

    def hash_merge_conflict(call, env, type)
      names, = iteration_parameters(call, 3)
      inner = env.merge(names.zip([type[1], type[2], type[2]]).to_h)
      result, code = hash_callback_value(call, env, inner)
      code = collection_element(call.block, type[2], result, code, context: "merge conflict result")
      parameters = %w[r2r_key r2r_old r2r_incoming]
      bindings = names.each_with_index.map do |name, index|
        value = index.zero? ? "(*r2r_key).clone()" : parameters[index]
        "let mut #{var(name)} = #{value};"
      end
      <<~RUST.strip
        result.merge_entry(key, value, |#{parameters.join(", ")}| {
          #{bindings.join("\n")}
          #{code}
        });
      RUST
    end

    def hash_slice(call, env, type, source)
      reject(call, "slice does not support a block") if call.block
      keys = args(call).map do |node|
        key_type, code = owned(node, env)
        type_mismatch(node, type[1], key_type, context: "slice key") unless key_type == type[1]
        code
      end
      output = [:hash, type[1], type[2], false]
      [output, <<~RUST.strip]
        {
          let source = #{source};
          let keys: [#{rust_type(type[1])}; #{keys.length}] = [#{keys.join(", ")}];
          let result = R2rHash::new(None);
          for key in keys {
            if let Some(value) = source.get(&key) { result.set(key, value); }
          }
          result
        }
      RUST
    end

    def hash_transform(call, env, type, source)
      reject(call, "#{call.name} takes only a block") unless args(call).empty?
      keys = call.name == :transform_keys
      item = keys ? type[1] : type[2]
      if symbol_block?(call)
        parameter = "v_r2r_symbol_item"
        result, code = symbol_block_value(call, env, item)
      else
        names, body = block_parts(call, 1)
        reject(call, "expected one expression in #{call.name} block") unless body.one?
        parameter = var(names.first)
        inner = env.merge(names.first => [:ref, item])
        result, code = result_iteration(call, env, inner, callback: true) { owned(body.first, inner) }
      end
      output = [:hash, nil, nil, false]
      hash_types(call, output, keys ? result : type[1], keys ? type[2] : result)
      [output, <<~RUST.strip]
        {
          let result = R2rHash::new(None);
          for (key, value) in (#{source}).iter() {
            let #{parameter} = &#{keys ? "key" : "value"};
            let transformed = #{code};
            result.set(#{keys ? "transformed, value" : "key, transformed"});
          }
          result
        }
      RUST
    end
  end
end
