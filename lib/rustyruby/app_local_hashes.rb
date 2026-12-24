module RustyRuby
  module AppLocalHashes
    # Optimize only a fresh method-local integer table whose entire lifetime
    # consists of stores and fetches. Neither identity nor order is observable.
    def find_local_hashes(method)
      return unless method.body.is_a?(Prism::StatementsNode)
      method.body.body[0...-1].each do |write|
        next unless write.is_a?(Prism::LocalVariableWriteNode) && write.value.is_a?(Prism::HashNode)
        pairs = write.value.elements
        next if pairs.empty? || !pairs.all? { |p| integer_entry?(p) }
        next if method.parameters&.compact_child_nodes&.any? { |p| p.name == write.name }
        uses = []
        next unless local_table_uses?(method.body, write, uses)
        @local_tables ||= Set.new.compare_by_identity
        @local_tables.merge(uses << write.value)
      end
    end

    def integer_entry?(pair)
      pair.is_a?(Prism::AssocNode) && pair.key.is_a?(Prism::IntegerNode) && pair.value.is_a?(Prism::IntegerNode)
    end

    def local_table_uses?(node, write, uses)
      return true if node.equal?(write)
      if node.is_a?(Prism::CallNode)
        if node.receiver.is_a?(Prism::LocalVariableReadNode) && node.receiver.name == write.name
          return false unless %i[fetch []=].include?(node.name) && !node.block && args(node).size == 2 && !node.safe_navigation?
          return false if node.name == :fetch && !args(node).last.is_a?(Prism::IntegerNode)
          uses << node
          return args(node).all? { |arg| local_table_uses?(arg, write, uses) }
        end
        return false if node.block && node.name != :times
      elsif node.respond_to?(:name) && node.name == write.name
        return false
      end
      node.compact_child_nodes.all? { |child| local_table_uses?(child, write, uses) }
    end

    def local_table_call(call, env)
      key_node, value_node = args(call)
      table = var(call.receiver.name)
      key = local_integer(key_node, env)
      if call.name == :[]= && counter_update?(call, key_node, value_node)
        initial = local_integer(args(value_node.receiver).last, env)
        delta = local_integer(args(value_node).first, env)
        sum = checked_runtime_value(value_node, "slot.checked_add(#{delta})", "integer outside i64 range")
        return [:int, "{ let slot = #{table}.entry(#{key}).or_insert(#{initial}); let value = #{sum}; *slot = value; value }"]
      end
      value = local_integer(value_node, env)
      action = if call.name == :fetch
        "#{table}.get(&key).copied().unwrap_or(value)"
      else
        "#{table}.insert(key, value); value"
      end
      [:int, "{ let key = #{key}; let value = #{value}; #{action} }"]
    end

    # Only collapse repeated reads of the same key with literal operands.
    def counter_update?(store, key, addition)
      return false unless key.is_a?(Prism::LocalVariableReadNode) && addition.is_a?(Prism::CallNode) &&
        addition.name == :+ && !addition.block && !addition.safe_navigation? &&
        args(addition).one? && args(addition).first.is_a?(Prism::IntegerNode)
      fetch = addition.receiver
      return false unless @local_tables.include?(fetch) && fetch.name == :fetch &&
        fetch.receiver.name == store.receiver.name
      other = args(fetch).first
      other.is_a?(Prism::LocalVariableReadNode) && other.name == key.name
    end

    def local_integer(node, env)
      type, code = owned(node, env)
      type_mismatch(node, :int, type, context: "integer hash") unless type == :int
      code
    end
  end
end
