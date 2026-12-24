# frozen_string_literal: true

module RustyRuby
  module AppCharacterIteration
    # Only discard-position loops can elide the Array returned by each.
    def character_loop(call, env)
      chars = call.receiver
      return unless %i[each each_with_index].include?(call.name) && args(call).empty?
      return unless chars.is_a?(Prism::CallNode) && chars.name == :chars && chars.receiver &&
        args(chars).empty? && !chars.block && !chars.safe_navigation?
      text = character_source(chars.receiver, call.block, env)
      return unless text

      names, body = call.name == :each ? block_parts(call, 1) : iteration_parameters(call, 2)
      inner = env.dup
      inner[names[0]] = [:ref, :string] if names[0]
      inner[names[1]] = :int if names[1]
      code = result_iteration(call, env, inner) { iteration_body(body, inner) }
      character_loop_code(call, text, names, code)
    end

    # Ruby snapshots the string before the first yield. Keep a copy if
    # the block can rebind it or the receiver borrows from another object.
    def character_source(node, block, env)
      return rust_string(node.unescaped) if node.is_a?(Prism::StringNode)
      type, text = borrowing(node, env)
      return unless type == :string
      local = direct_local_reference(node)
      return text if local && !local_reassigned?(block, local.name)
      owned(node, env).last
    end

    def character_loop_code(call, text, names, body)
      pattern = "(r2r_offset, r2r_char)"
      iterator = "r2r_text.char_indices()"
      bindings = []
      if names[0]
        bindings << "let #{var(names[0])} = &r2r_text[r2r_offset..r2r_offset + r2r_char.len_utf8()];"
      end
      if names[1]
        pattern = "(r2r_index, #{pattern})"
        iterator += ".enumerate()"
        index = checked_runtime_value(call, "i64::try_from(r2r_index).ok()", "iteration index outside i64 range")
        bindings << "let mut #{var(names[1])} = #{index};"
      end
      "{ let r2r_text = #{text}; for #{pattern} in #{iterator} {\n#{bindings.join("\n")}\n#{body}\n} }"
    end
  end
end
