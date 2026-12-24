module RustyRuby
  module AppParallel
    LOCAL_STORAGE = {
      hash: "a Hash", set: "a Set", shared: "an aliased Array",
      enumerator: "an Enumerator", surface: "a native surface"
    }.freeze

    def check_parallel_type(node, type, role)
      reason = thread_local_storage(type)
      return unless reason
      reject(node, "Parallel.map cannot share #{reason} between threads (#{role}). " \
        "Pass plain values or immutable Data.define fields and build mutable state inside the worker.", kind: :ownership)
    end

    # A Data handle can be shared only when every field can be shared too.
    def thread_local_storage(type, seen = Set.new)
      return unless seen.add?(type)
      return "a Random generator" if type == :random
      return "a helper block" if type.is_a?(AppHelperBlocks::HelperBlockScope)
      return "an owned Result" if affine_type?(type)
      if (record = @records[type])
        return "a mutable Struct" if record[:kind] == :struct
        fields = record[:types].to_a
      elsif object_type?(type)
        return "a mutable #{type.last} instance" if mutable_object?(type.last)
        fields = @objects.fetch(type.last)[:fields].to_h.values
      elsif type.is_a?(Array)
        return LOCAL_STORAGE[type.first] if LOCAL_STORAGE.key?(type.first)
        fields = type.drop(1)
      end
      nested_storage(fields, seen) if fields
    end

    def nested_storage(fields, seen)
      fields.each do |field|
        reason = thread_local_storage(field, seen)
        return reason if reason
      end
      nil
    end

    # Prism counts outward from each nested block. A worker's own parameters
    # and locals can shadow names in the enclosing method.
    def check_parallel_captures(node, env, depth = 0)
      depth += 1 if node.is_a?(Prism::BlockNode)
      if node.is_a?(Prism::LocalVariableReadNode) && node.depth >= depth
        check_parallel_type(node, env[node.name], "captured #{node.name}")
      elsif node.is_a?(Prism::YieldNode)
        reject(node, "Parallel.map cannot invoke an outer block with yield", kind: :ownership)
      elsif outer_write?(node, depth)
        reject(node, "Parallel.map cannot assign to outer local #{node.name}. Return a value from each worker.", kind: :ownership)
      elsif (name = env[AppRecords::RECORD_SELF]) && uses_record_self?(node, name)
        check_parallel_type(node, name, "captured self")
      elsif (type = env[AppObjectFields::OBJECT_TYPE]) && captures_object_self?(node, type)
        check_parallel_type(node, type, "captured self")
      end
      node.compact_child_nodes.each { |child| check_parallel_captures(child, env, depth) }
    end

    def outer_write?(node, depth)
      case node
      when Prism::LocalVariableWriteNode, Prism::LocalVariableTargetNode, Prism::LocalVariableOperatorWriteNode,
           Prism::LocalVariableAndWriteNode, Prism::LocalVariableOrWriteNode
        node.depth >= depth
      end
    end

    def captures_object_self?(node, type)
      return true if node.is_a?(Prism::SelfNode) || node.is_a?(Prism::InstanceVariableReadNode)
      return true if AppObjectFields::INSTANCE_WRITES.any? { |kind| node.is_a?(kind) }
      return false unless node.is_a?(Prism::CallNode) && node.receiver.nil?
      klass = @objects.fetch(type.last)
      klass[:methods].key?(node.name) || klass[:readers].include?(node.name.to_s)
    end
  end
end
