module RustyRuby
  module AppSafeNavigation
    def safe_navigation_expr(call, env)
      reject(call, "safe navigation does not support blocks") if call.block
      reject(call, "safe navigation assignment is unsupported") if call.name.to_s.end_with?("=")
      reject(call, "safe navigation requires a receiver") unless call.receiver
      reject_safe_owned_capture(call.arguments, env) if call.arguments
      type, = expr(call.receiver, env)
      return [:nil, "()"] if type == :nil
      base = type.is_a?(Array) && type.first == :ref ? type.last : type
      reject(call.receiver, "safe navigation cannot move an owned Result") if affine_type?(base)
      if call.name == :nil? && args(call).empty?
        _, receiver = owned(call.receiver, env)
        return [[:option, :bool], "(#{receiver}).map(|_| false)"] if base.is_a?(Array) && base.first == :option
        return [:bool, "{ let _ = #{receiver}; false }"]
      end
      unless base.is_a?(Array) && base.first == :option
        ordinary = call.copy(flags: 0)
        @source_origins[ordinary] = location_for(call)
        return owned(ordinary, env)
      end
      member = base.last
      reject(call.receiver, "safe navigation cannot move an owned Result") if affine_type?(member)
      reject(call.receiver, "safe navigation requires a typed optional receiver") unless member
      name = fresh_owned_name("r2r_safe_receiver").to_sym
      local = Prism.parse("#{name} = nil\n#{name}").value.statements.body.last
      @source_origins[local] = location_for(call.receiver)
      ordinary = call.copy(flags: 0, receiver: local)
      @source_origins[ordinary] = location_for(call)
      inner = env.merge(name => member)
      result_type, result = owned(ordinary, inner)
      reject(call, "safe navigation cannot return an owned Result") if affine_type?(result_type)
      receiver_type, receiver = owned(call.receiver, env)
      reject(call.receiver, "safe navigation requires an optional receiver") unless receiver_type == base
      operation = result_type.is_a?(Array) && result_type.first == :option ? "and_then" : "map"
      output = result_type.is_a?(Array) && result_type.first == :option ? result_type : [:option, result_type]
      [output, "{ let r2r_safe_value = #{receiver}; r2r_safe_value.#{operation}(|#{var(name)}| #{result}) }"]
    end

    def reject_safe_owned_capture(node, env)
      if node.is_a?(Prism::LocalVariableReadNode) && affine_type?(env[node.name])
        reject(node, "safe navigation cannot move an owned Result from an argument", kind: :ownership)
      end
      node.compact_child_nodes.each { |child| reject_safe_owned_capture(child, env) }
    end
  end
end
