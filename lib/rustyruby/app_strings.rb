module RustyRuby
  module AppStrings
    def local_reassigned?(node, name)
      return false unless node
      return true if (node.is_a?(Prism::LocalVariableWriteNode) || node.is_a?(Prism::LocalVariableOperatorWriteNode)) && node.name == name
      node.compact_child_nodes.any? { |child| local_reassigned?(child, name) }
    end

    def collection_changed?(node, name)
      return false unless node
      return true if (node.is_a?(Prism::LocalVariableWriteNode) || node.is_a?(Prism::LocalVariableOperatorWriteNode)) && node.name == name
      if node.is_a?(Prism::CallNode) && %i[<< []=].include?(node.name)
        return true if direct_local_reference(node.receiver)&.name == name
      end
      node.compact_child_nodes.any? { |child| collection_changed?(child, name) }
    end

    def mutable_string_parameters(env, names, body)
      names.filter_map do |name|
        next unless body.any? { |node| local_reassigned?(node, name) }
        type = env[name]
        next unless type == :string || type == [:ref, :string]
        env[name] = :string
        value = type == :string ? var(name) : "#{var(name)}.to_string()"
        "let mut #{var(name)} = #{value};"
      end
    end

    def string_transform(call, env)
      return unless call.receiver && %i[upcase downcase strip].include?(call.name)
      reject(call, "#{call.name} takes no arguments or block; locale/options are not supported") unless args(call).empty? && !call.block
      type, receiver = borrowing(call.receiver, env)
      require_present(call.receiver, type, call.name)
      type_mismatch(call.receiver, :string, type, context: "#{call.name} receiver") unless type == :string
      code = case call.name
      when :upcase then "(#{receiver}).to_uppercase()"
      when :downcase then "(#{receiver}).chars().flat_map(char::to_lowercase).collect::<String>()"
      when :strip then "(#{receiver}).trim_matches(|c: char| matches!(c, '\\0' | '\\t' | '\\n' | '\\x0b' | '\\x0c' | '\\r' | ' ')).to_owned()"
      end
      [:string, code]
    end

    def string_append(node, env, discard: false)
      name = var(node.name)
      type, suffix = owned(node.value, env)
      type_mismatch(node.value, :string, type, context: "String += operand") unless type == :string
      # Snapshot only for a self-reassigning RHS; ordinary += can append in place.
      before = local_reassigned?(node.value, node.name)
      snapshot = before ? "let r2r_before = #{name}.clone();" : ""
      restore = before ? "#{name} = r2r_before;" : ""
      value = discard ? "()" : "#{name}.clone()"
      [:string, mark(node, "{ #{snapshot} let r2r_suffix = #{suffix}; #{restore} #{name}.push_str(&r2r_suffix); #{value} }")]
    end

    def string_array_join(call, env)
      return unless call.receiver && call.name == :join
      reject(call, "Array<String>#join accepts zero or one String separator and no block") unless args(call).size <= 1 && !call.block
      type, receiver = expr(call.receiver, env)
      base = type.is_a?(Array) && type.first == :ref ? type.last : type
      require_present(call.receiver, base, "join")
      base[1] = :string if base.is_a?(Array) && base.first == :vec && base[1].nil?
      reject(call.receiver, "join requires Array<String>; numeric, nested, and unknown element types are not supported") unless base == [:vec, :string]
      if args(call).empty?
        separator = rust_string("")
      else
        argument = args(call).first
        separator_type, separator = if argument.is_a?(Prism::StringNode)
          [:string, rust_string(argument.unescaped)]
        else
          owned(argument, env)
        end
        type_mismatch(args(call).first, :string, separator_type, context: "join separator") unless separator_type == :string
      end
      reference = direct_local_reference(call.receiver)
      local_type = env[reference.name] if reference
      if local_type.is_a?(Array) && local_type.first == :shared
        code = "{ let r2r_list = std::rc::Rc::clone(&#{var(reference.name)}); let r2r_separator = #{separator}; let r2r_values: &[String] = &r2r_list.borrow(); let r2r_joined = r2r_values.join(&r2r_separator); r2r_joined }"
      elsif reference
        code = "{ let r2r_separator = #{separator}; let r2r_values: &[String] = &(#{receiver}); r2r_values.join(&r2r_separator) }"
      else
        _, receiver = owned(call.receiver, env)
        code = "{ let r2r_list: Vec<String> = #{receiver}; let r2r_separator = #{separator}; r2r_list.join(&r2r_separator) }"
      end
      [:string, code]
    end
  end
end
