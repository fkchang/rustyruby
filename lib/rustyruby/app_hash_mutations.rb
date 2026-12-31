module RustyRuby
  module AppHashMutations
    HASH_MUTATIONS = %i[merge! update delete clear store replace delete_if keep_if].freeze

    def hash_mutation(call, env, type, source)
      case call.name
      when :merge!, :update then hash_merge(call, env, type, source, mutate: true)
      when :delete then hash_lookup(call, env, type, source)
      when :store then hash_store(call, env, type, source)
      when :replace then hash_replace(call, env, type, source)
      when :delete_if, :keep_if then hash_filter_mutation(call, env, type, source)
      when :clear
        reject(call, "clear takes no arguments or block") unless args(call).empty? && !call.block
        [type, "{ let table = #{source}; table.clear(); table }"]
      end
    end

    def hash_replace(call, env, type, source)
      argument, = args(call)
      reject(call, "replace requires one Hash and no block") unless args(call).one? && !call.block
      other, replacement = hash_input(argument, env, type)
      reject(argument, "replace expects a Hash") unless other.is_a?(Array) && other.first == :hash
      fill_hash_type(type, other)
      fill_hash_type(other, type)
      require_hash_members(call.receiver, type)
      if type[3] != other[3]
        reject(argument, "replace requires matching Hash default types")
      end
      unless other == type
        unless type[1] == other[1] && optional_value?(type[2]) && type[2].last == other[2]
          type_mismatch(argument, type, other, context: "replacement Hash")
        end
        replacement = <<~RUST.strip
          {
            let input = #{replacement};
            let widened = R2rHash::new(None);
            for (key, value) in input.iter() { widened.set(key, Some(value)); }
            widened
          }
        RUST
      end
      [type, "{ let table = #{source}; let replacement = #{replacement}; table.replace(&replacement); table }"]
    end

    def hash_lookup(call, env, type, source)
      values = args(call)
      remove = call.name == :delete
      unless values.one? || (!remove && values.size == 2 && !call.block)
        reject(call, "invalid #{call.name} arguments")
      end
      key_type, key = owned(values.first, env)
      type[1] ||= key_type if %i[string int symbol].include?(key_type)
      if !type[2] && values.size == 2
        fallback = insertion_type(values.last, env)
        type[2] = fallback if fallback && hash_value_type?(fallback)
      end
      require_hash_members(call.receiver, type)
      type_mismatch(values.first, type[1], key_type, context: "hash key") unless key_type == type[1]
      setup = "let table = #{source}; let key = #{key};"
      lookup = "table.#{remove ? 'remove' : 'get'}(&key)"
      return hash_lookup_block(call, env, type, setup, lookup) if call.block
      return collection_lookup(type[2], "{ #{setup} #{lookup} }") if remove
      if values.size == 2
        fallback_type, fallback = owned(values.last, env)
        result = collection_element_type([type[2], fallback_type])
        fallback = collection_element(values.last, result, fallback_type, fallback, context: "hash fallback")
        lookup += ".map(Some)" if result != type[2]
        return [result, "{ #{setup} let fallback = #{fallback}; #{lookup}.unwrap_or(fallback) }"]
      end
      [type[2], "{ #{setup} #{checked_runtime_value(call, lookup, 'key not found')} }"]
    end

    def hash_lookup_block(call, env, type, setup, lookup)
      names, = iteration_parameters(call, 1)
      inner = names.empty? ? env.dup : env.merge(names.first => type[1])
      fallback_type, fallback = hash_callback_value(call, env, inner)
      result = collection_element_type([type[2], fallback_type])
      missing = collection_element(call.block, result, fallback_type, fallback, context: "hash fallback")
      present = collection_element(call, result, type[2], "value", context: "hash lookup result")
      binding = "let mut #{var(names.first)} = key;" unless names.empty?
      [result, <<~RUST.strip]
        {
          #{setup}
          match #{lookup} {
            Some(value) => #{present},
            None => { #{binding} #{missing} }
          }
        }
      RUST
    end

    def hash_filter_mutation(call, env, type, source)
      reject(call, "#{call.name} takes no arguments") unless args(call).empty?
      require_hash_members(call.receiver, type)
      names, = iteration_parameters(call, 2)
      inner = env.merge(names.zip(type[1,2]).to_h)
      bindings = names.zip(["key.clone()", "value"]).map { |name, value| "let mut #{var(name)} = #{value};" }
      result, body = hash_callback_value(call, env, inner)
      truth = logical_truth(result, "{ #{body} }")
      truth = "!(#{truth})" if call.name == :keep_if
      [type, <<~RUST.strip]
        {
          let table = #{source};
          for (key, value) in table.iter() {
            if { #{bindings.join(' ')} #{truth} } { table.remove(&key); }
          }
          table
        }
      RUST
    end

    def hash_callback_value(call, env, inner)
      body = call.block.body
      return [:nil, "()"] if !body || body.body.empty?
      pending = body.body.dup
      until pending.empty?
        node = pending.pop
        if node.is_a?(Prism::ReturnNode) || node.is_a?(Prism::NextNode)
          reject(node, "return and next in a hash callback are unsupported")
        end
        pending.concat(node.compact_child_nodes)
      end
      type, value = result_iteration(call, env, inner, callback: true) { app_branch_value(body, inner, call.block) }
      [type, "{ #{value} }"]
    end
  end
end
