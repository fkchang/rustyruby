module RustyRuby
  module AppSafeNavigation
    def safe_navigation_expr(call, env)
      reject(call, "safe navigation does not support blocks") if call.block
      reject(call, "safe navigation assignment is unsupported") if call.name.to_s.end_with?("=")
      reject(call, "safe navigation requires a receiver") unless call.receiver
      reject_safe_owned_capture(call.arguments, env) if call.arguments
      base, receiver = owned(call.receiver, env)
      return [:nil, receiver] if base == :nil
      reject(call.receiver, "safe navigation cannot move an owned Result") if affine_type?(base)
      if call.name == :nil? && args(call).empty?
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
      operation = result_type.is_a?(Array) && result_type.first == :option ? "and_then" : "map"
      output = result_type.is_a?(Array) && result_type.first == :option ? result_type : [:option, result_type]
      [output, "{ let r2r_safe_value = #{receiver}; r2r_safe_value.#{operation}(|#{var(name)}| #{result}) }"]
    end

    VALUE_MUTATORS = %i[<< push append concat insert prepend unshift pop shift delete delete_at delete_if clear replace store update add].freeze

    # Ruby raises NoMethodError only if the receiver is nil when the call runs.
    # A rejected call on a record field that may be nil, and that nil does not
    # respond to, is retried with the field checked at run time. Other Optional
    # values keep the compile-time missing-value check. Yields the call on the
    # present value, its environment, and the Rust statement that binds that value.
    def checking_receiver(call, env)
      saved = env.dup
      yield call, env, nil
    rescue Unsupported => rejection
      # A rejection that has already passed through a nested call is final:
      # compiling that call again would fail again, once more at every level.
      raise unless @final_rejections.add?(rejection) && call.receiver
      env.replace(saved)
      present = begin
        present_receiver(call, env)
      rescue Unsupported
        nil
      end
      raise rejection unless present
      checked_call = present.first
      result = finally_rejecting { yield(*present) }
      # The retry compiled a copy of the call, so a chain such as kid.mom.mom.name
      # must see the original call as the field read it is.
      @record_field_reads.add(call) if @record_field_reads.include?(checked_call)
      result
    end

    def finally_rejecting
      yield
    rescue Unsupported => rejection
      @final_rejections.add(rejection)
      raise
    end

    def present_receiver(call, env)
      return unless call.is_a?(Prism::CallNode) && call.receiver && !call.safe_navigation? && !nil.respond_to?(call.name)
      return unless @record_field_reads.include?(call.receiver)
      type, receiver = owned(call.receiver, env)
      member = type.last if type.is_a?(Array) && type.first == :option
      return unless member && !affine_type?(member) && !mutates_copy?(member, call.name)
      name = fresh_owned_name("r2r_present_receiver").to_sym
      present = checked_runtime_value(call, receiver, "undefined method '#{call.name}' for nil")
      [call_on_local(call, name), env.merge(name => member), "let mut #{var(name)} = #{present};"]
    end

    # The same call with a generated local as its receiver.
    def call_on_local(call, name)
      ordinary = call.copy(receiver: local_read(name, call.receiver))
      @source_origins[ordinary] = location_for(call)
      ordinary
    end

    # A read of a generated local whose errors point at the source it stands for.
    def local_read(name, origin)
      local = Prism.parse("#{name} = nil\n#{name}").value.statements.body.last
      @source_origins[local] = location_for(origin)
      local
    end

    # Strings and collections are copied when read, so a write to the checked
    # value would be lost.
    def mutates_copy?(type, method_name)
      copied = type == :string || (type.is_a?(Array) && %i[vec hash set].include?(type.first))
      copied && (VALUE_MUTATORS.include?(method_name) || method_name.end_with?("!") || method_name == :[]=)
    end

    def reject_safe_owned_capture(node, env)
      if node.is_a?(Prism::LocalVariableReadNode) && affine_type?(env[node.name])
        reject(node, "safe navigation cannot move an owned Result from an argument", kind: :ownership)
      end
      node.compact_child_nodes.each { |child| reject_safe_owned_capture(child, env) }
    end
  end
end
