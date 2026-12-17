module RustyRuby
  module AppShortCircuit
    def logical_local?(node)
      node.is_a?(Prism::LocalVariableOrWriteNode) || node.is_a?(Prism::LocalVariableAndWriteNode)
    end

    def logical_condition?(node)
      node.is_a?(Prism::AndNode) || node.is_a?(Prism::OrNode)
    end

    def logical_truth(type, value)
      return value if type == :bool
      return "{ let _ = #{value}; false }" if type == :nil
      return "{ let _ = #{value}; true }" unless optional_value?(type)
      type.last == :bool ? "(#{value}).unwrap_or(false)" : "(#{value}).is_some()"
    end

    def logical_operand(node, env)
      type, value = owned(node, env)
      reject(node, "check a Result explicitly before using a logical operator", kind: :ownership) if affine_type?(type)
      [type, value]
    end

    def logical_guard(node, env)
      conjunction = node.is_a?(Prism::AndNode)
      if conjunction && (local = direct_local_reference(node.left))
        return local.name if optional_value?(env[local.name])
      end
      name, present = presence_test(node.left, env)
      name if name && present == conjunction
    end

    def narrow_logical_local(name, source, branch)
      type = branch.fetch(name)
      type = type.last if type.first == :ref
      branch[name] = [:ref, type.last]
      "let #{var(name)} = #{source}.as_ref().unwrap();"
    end

    # The right operand is a conditional branch, including for ownership checks.
    def logical_branch(env, name = nil, source = "r2r_left")
      branch = env.dup
      prefix = name ? narrow_logical_local(name, source, branch) : ""
      result, value = with_result_control { yield branch }
      merge_owned_moves(env, branch)
      [result, prefix.empty? ? value : "{ #{prefix} #{value} }"]
    end

    def logical_expr(node, env, discard: false, fallback: false)
      conjunction = node.is_a?(Prism::AndNode)
      presence = helper_block_presence(node.left, env)
      unless presence.nil?
        return [:nil, "()"] if fallback && conjunction && !presence
        return discard ? [:nil, "()"] : [:bool, presence.to_s] if presence != conjunction
        return [:nil, "{ #{statement(node.right, env)} }"] if discard
        return logical_operand(node.right, env)
      end
      lhs = node.left
      lhs = lhs.body.body.first while lhs.is_a?(Prism::ParenthesesNode) && lhs.body&.body&.one?
      type, left = if !conjunction && lhs.is_a?(Prism::AndNode)
        logical_expr(lhs, env, fallback: true)
      else
        logical_operand(node.left, env)
      end
      name = logical_guard(node, env)
      source = name && !optional_value?(type) ? var(name) : "r2r_left"
      return logical_action(node, env, type, left, name, source) if discard
      if lhs.is_a?(Prism::FalseNode) || lhs.is_a?(Prism::TrueNode) || type == :nil
        return [:nil, "()"] if fallback && conjunction && lhs.is_a?(Prism::FalseNode)
        take_right = conjunction == lhs.is_a?(Prism::TrueNode)
        return [type, left] unless take_right
        result, right = logical_operand(node.right, env)
        return [result, "{ let _ = #{left}; #{right} }"]
      end
      return [type, left] if !conjunction && type != :bool && !optional_value?(type)
      result, right = logical_branch(env, name, source) { |branch| logical_operand(node.right, branch) }
      if conjunction
        # In a && b || c both false and nil go directly to c. A failed
        # Boolean guard therefore needs no false/string union in Rust.
        if fallback && (type == :bool || type == [:option, :bool]) && result != :nil
          output = optional_value?(result) ? result : [:option, result]
          taken = collection_element(node.right, output, result, right)
          return [output, "{ let r2r_left = #{left}; if #{logical_truth(type, 'r2r_left')} { #{taken} } else { None } }"]
        end
        logical_and(node, type, left, result, right)
      else
        logical_or(node.right, type, left, result, right)
      end
    end

    def logical_action(node, env, type, left, name, source)
      conjunction = node.is_a?(Prism::AndNode)
      return [:nil, "{ let _ = #{left}; }"] if type == :nil && conjunction
      _, action = logical_branch(env, name, source) do |branch|
        action = case node.right
        when Prism::CallNode, Prism::ReturnNode, Prism::BreakNode, Prism::NextNode,
             Prism::LocalVariableWriteNode, Prism::AndNode, Prism::OrNode
          statement(node.right, branch)
        else
          "let _ = #{discarded_expr(node.right, branch)};"
        end
        [:nil, action]
      end
      test = logical_truth(type, "r2r_left")
      test = "!(#{test})" unless conjunction
      return [:nil, "{ let r2r_left = #{left}; if #{test} { #{action} } }"]
    end

    def logical_or(node, type, left, result, right)
      if type == :bool
        return [[:option, :bool], "if #{left} { Some(true) } else { let _ = #{right}; None }"] if result == :nil
        return [:bool, "(#{left} || #{right})"] if result == :bool
        return [[:option, :bool], "if #{left} { Some(true) } else { #{right} }"] if result == [:option, :bool]
        type_mismatch(node, :bool, result, context: "boolean operand")
      end
      # A Struct field that has only held nil takes its type from the fallback.
      type[1] = optional_value?(result) ? result.last : result if unresolved_optional?(type) && result != :nil
      inner = type.last
      if result == :nil
        result = type
        right = "{ let _ = #{right}; None }"
      end
      type_mismatch(node, inner, result, context: "optional fallback") unless result == inner || result == type
      pattern = inner == :bool ? "Some(r2r_present @ true)" : "Some(r2r_present)"
      present = result == type ? "Some(r2r_present)" : "r2r_present"
      [result, "match #{left} { #{pattern} => #{present}, _ => #{right} }"]
    end

    def logical_and(node, type, left, result, right)
      if type == :bool
        return [[:option, :bool], "if #{left} { let _ = #{right}; None } else { Some(false) }"] if result == :nil
        return [:bool, "(#{left} && #{right})"] if result == :bool
        return [result, "if #{left} { #{right} } else { Some(false) }"] if result == [:option, :bool]
        type_mismatch(node.right, :bool, result, context: "boolean operand")
      end
      return [result, "{ let _ = #{left}; #{right} }"] unless optional_value?(type)
      if type.last == :bool && ![:bool, [:option, :bool], :nil].include?(result)
        reject(node.right, "optional Boolean && requires a Boolean or nil result to preserve false")
      end
      test = logical_truth(type, "r2r_left")
      skipped = type.last == :bool ? "r2r_left" : "None"
      if result == :nil && type.last != :bool
        return [:nil, "{ let r2r_left = #{left}; if #{test} { #{right}; } }"]
      end
      output = result == :nil ? type : (optional_value?(result) ? result : [:option, result])
      taken = collection_element(node.right, output, result, right)
      [output, "{ let r2r_left = #{left}; if #{test} { #{taken} } else { #{skipped} } }"]
    end

    def logical_local_statement(node, env)
      type = env[node.name]
      if !type || type == :nil
        if node.is_a?(Prism::LocalVariableAndWriteNode)
          return "" if type
          env[node.name] = :nil
          return "let mut #{var(node.name)} = ();"
        end
        reject(node, "initialize #{node.name} before the branch or loop") if type && @result_control_depth.to_i.positive?
        env.delete(node.name)
        return local_assignment(node, env)
      end
      logical_local_write(node, env, standalone: true).last
    end

    def logical_local_write(node, env, standalone: false)
      name = var(node.name)
      type = env[node.name]
      reject(node, "initialize #{node.name} in a separate statement first") unless type && type != :nil
      if standalone && node.is_a?(Prism::LocalVariableOrWriteNode) && type.is_a?(Array) && type.first == :shared
        return [type, ""]
      end
      reject(node, "cannot conditionally rebind a borrowed or owned value") if affine_type?(type) ||
        (type.is_a?(Array) && %i[ref shared moved].include?(type.first))
      conjunction = node.is_a?(Prism::LocalVariableAndWriteNode)
      return [type, standalone ? "" : "#{name}.clone()"] if !conjunction && type != :bool && !optional_value?(type)
      narrowed = node.name if conjunction && optional_value?(type)
      result, right = logical_branch(env, narrowed) { |branch| logical_operand(node.value, branch) }
      if standalone && !conjunction && optional_value?(type) && result == type.last && @result_control_depth.to_i.zero?
        _, value = logical_or(node.value, type, name, result, right)
        env[node.name] = result
        return [result, "let mut #{name} = #{value};"]
      end
      stored = collection_element(node.value, type, result, right, context: "local #{node.name}")
      test = logical_truth(type, name)
      test = "!(#{test})" unless conjunction
      prior = conjunction && optional_value?(type) ? "let r2r_left = #{name}.clone();" : ""
      update = "if #{test} { #{prior} #{name} = #{stored}; }"
      [type, standalone ? update : "{ #{update} #{name}.clone() }"]
    end

    def logical_index_write(node, env)
      reject(node, "logical Hash assignment requires one key") unless args(node).one? && !node.block
      type, source = logical_operand(node.receiver, env)
      reject(node, "logical indexed assignment requires a Hash") unless type.is_a?(Array) && type.first == :hash
      key_type, key = owned(args(node).first, env)
      type_mismatch(args(node).first, type[1], key_type, context: "hash key") if type[1] && type[1] != key_type
      result, right = logical_branch(env) { |branch| logical_operand(node.value, branch) }
      type[1] ||= key_type
      type[2] ||= result
      hash_types(node, type, key_type, type[2])
      stored = collection_element(node.value, type[2], result, "incoming.clone()", context: "hash value")
      lookup = "table.get(&key)"
      lookup += ".or_else(|| table.default_value())" if type[3]
      lookup += ".flatten()" if optional_value?(type[2])
      item = optional_value?(type[2]) ? type[2].last : type[2]
      conjunction = node.is_a?(Prism::IndexAndWriteNode)
      test = logical_truth([:option, item], "before")
      test = "!(#{test})" unless conjunction
      definite = type[3] || (!conjunction && result == item)
      output = definite ? item : [:option, item]
      taken = collection_element(node.value, output, result, "incoming", context: "hash value")
      [output, <<~RUST.strip]
        {
          let table = #{source};
          let key = #{key};
          let before = #{lookup};
          if #{test} {
            let incoming = #{right};
            table.set(key, #{stored});
            #{taken}
          } else { #{definite ? "before.unwrap()" : "before"} }
        }
      RUST
    end
  end
end
