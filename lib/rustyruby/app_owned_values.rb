module RustyRuby
  module AppOwnedValues
    def value_type(type)
      type = type[1] while type.is_a?(Array) && %i[owned moved].include?(type.first)
      type
    end

    def affine_type?(type)
      type = value_type(type)
      type == :io_error || (type.is_a?(Array) && type.first == :result)
    end

    def binding_identity(name, type)
      type = type[1] while type.is_a?(Array) && type.first == :moved
      return type[2] if type.is_a?(Array) && type.first == :owned
      var(name) if affine_type?(type)
    end

    def local_value(name, env, node)
      reject(node, "unbound local #{name}") unless env.key?(name)
      type = env.fetch(name)
      reject(node, "a helper block can only be called or forwarded with &#{name}") if type.is_a?(AppHelperBlocks::HelperBlockScope)
      if type.is_a?(Array) && type.first == :moved
        reject(node, "#{name} has been moved; use a new value. Predicates and display borrow, but assignment, matching, value!, and expect consume Results.", kind: :ownership)
      end
      return [type[1], type[2]] if type.is_a?(Array) && type.first == :owned
      return [[:ref, type.last], "&*#{var(name)}.borrow()"] if type.is_a?(Array) && type.first == :shared
      [type, var(name)]
    end

    def consume_local(reference, env)
      return unless reference
      identity = binding_identity(reference.name, env[reference.name])
      return unless identity
      env.keys.each do |name|
        type = env[name]
        env[name] = [:moved, type] if binding_identity(name, type) == identity && !(type.is_a?(Array) && type.first == :moved)
      end
    end

    def owned_assignment(node, env)
      reference = direct_local_reference(node.value)
      if @persistent_locals && node.name.to_s.start_with?("__r2r_repl_result_") && reference
        type, = local_value(reference.name, env, reference)
        if affine_type?(type)
          env[node.name] = env.fetch(reference.name)
          return ""
        end
      end
      nil
    end

    def fresh_owned_name(prefix)
      @owned_binding_sequence += 1
      "#{prefix}_#{@owned_binding_sequence}"
    end

    def bind_owned(node, type, code, previous, env)
      if previous && @result_control_depth.to_i.positive?
        reject(node, "reassigning an owned Result inside a branch or loop is not supported yet; return a new Result instead", kind: :ownership)
      end
      type_mismatch(node.value, value_type(previous), type, context: "local #{node.name}") if previous && value_type(previous) != type
      name = fresh_owned_name("r2r_owned")
      env[node.name] = [:owned, type, name]
      "let mut #{name} = #{code};"
    end

    def merge_owned_moves(env, *branches)
      identities = branches.flat_map do |branch|
        branch.filter_map { |name, type| binding_identity(name, type) if type.is_a?(Array) && type.first == :moved }
      end
      env.keys.each do |name|
        type = env[name]
        env[name] = [:moved, type] if identities.include?(binding_identity(name, type)) && !(type.is_a?(Array) && type.first == :moved)
      end
    end

    def with_result_control
      previous = @result_control_depth
      @result_control_depth = previous.to_i + 1
      yield
    ensure
      @result_control_depth = previous
    end

    def reject_owned_native_capture(node, env)
      if node.is_a?(Prism::LocalVariableReadNode) && node.depth.positive? && affine_type?(env[node.name])
        reject(node, "capturing an owned Result in a native callback is not supported yet", kind: :ownership)
      end
      node.compact_child_nodes.each { |child| reject_owned_native_capture(child, env) }
    end

    def result_iteration(node, outer, inner, callback: false)
      previous = @declared_result
      @declared_result = nil if callback
      bindings = []
      if node.respond_to?(:block) && node.block.is_a?(Prism::BlockNode)
        parameters = node.block.parameters&.parameters&.requireds || []
        body = node.block.body.is_a?(Prism::StatementsNode) ? node.block.body.body : []
        names = parameters.flat_map { |param| param.is_a?(Prism::MultiTargetNode) ? param.lefts.map(&:name) : param.name }
        bindings = mutable_string_parameters(inner, names, body)
      end
      code = with_result_control { yield }
      unless bindings.empty?
        code = if code.is_a?(Array)
          [code.first, "{ #{bindings.join(' ')} #{code.last} }"]
        else
          bindings.join("\n") + "\n" + code
        end
      end
      moved = inner.any? do |name, type|
        type.is_a?(Array) && type.first == :moved &&
          outer.any? { |outer_name, outer_type| !(outer_type.is_a?(Array) && outer_type.first == :moved) && binding_identity(outer_name, outer_type) == binding_identity(name, type) }
      end
      reject(node, "cannot consume an outer Result in a repeated block; create it inside the block or consume it outside", kind: :ownership) if moved
      code
    ensure
      @declared_result = previous
    end
  end
end
