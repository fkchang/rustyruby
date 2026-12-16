module RustyRuby
  module AppPatterns
    PATTERN_SCALARS = %i[int float string symbol bool nil].freeze
    PATTERN_LITERALS = [Prism::IntegerNode, Prism::FloatNode, Prism::StringNode,
      Prism::SymbolNode, Prism::TrueNode, Prism::FalseNode, Prism::NilNode].freeze
    PatternProbe = Struct.new(:steps, :bindings, :locals)
    private_constant :PatternProbe

    def pattern_predicate(node, env)
      reference = direct_local_reference(node.value)
      reject(reference, "Result matching requires case/in with Ok and Err arms") if reference && affine_type?(env[reference.name])
      type, subject, shared = pattern_subject(node.value, env)
      validate_pattern_subject(node.value, type)
      probe, = pattern_probe(node.pattern, type, env, shared: shared, captures: false)
      [:bool, "{ let r2r_pattern_subject = #{subject}; #{probe}.is_some() }"]
    end

    private

    def pattern_subject(node, env)
      reference = direct_local_reference(node)
      binding = env[reference.name] if reference
      if binding.is_a?(Array) && binding.first == :shared && array_type?(binding.last)
        return [binding.last, "std::rc::Rc::clone(&#{var(reference.name)})", true]
      end
      handle = shared_array_mutation(node, env) || shared_block_chain(node, env)
      return [handle.first.last, handle.last, true] if handle && array_type?(handle.first.last)
      type, subject = owned(node, env)
      [type, subject, false]
    end

    def validate_pattern_subject(node, type)
      return if PATTERN_SCALARS.include?(type)
      return if optional_value?(type) || (array_type?(type) && type.last)
      return if type.is_a?(Array) && type.first == :hash && type[1] && type[2]
      reject(node, "pattern matching requires a scalar, a typed Array or Hash, or a Result with Ok and Err arms")
    end

    def collection_match(node, env, type, subject, shared, value:)
      validate_pattern_subject(node.predicate, type)
      fallthrough = env.dup
      arms = node.conditions.map do |arm|
        compile_collection_arm(arm, fallthrough, type, shared, value: value)
      end
      fallback, fallback_type, fallback_env = pattern_fallback(node, fallthrough, value: value)
      merge_owned_moves(env, *arms.map(&:last), fallback_env)
      branch_types = (arms.map { |arm| arm[2] } + [fallback_type]).compact.uniq
      reject(node, "case/in branches must return the same type") if branch_types.size > 1
      result_type = branch_types.first || @app_active_return || :nil
      code = arms.reverse_each.reduce(fallback) { |remaining, arm| render_pattern_arm(arm, remaining) }
      [result_type, "{ let r2r_pattern_subject = #{subject};\n#{app_indent(code)}\n}"]
    end

    def render_pattern_arm(arm, remaining)
      probe, names, _, body = arm
      <<~RUST.chomp
        match #{probe} {
            Some(#{names}) => {
        #{app_indent(app_indent(body))}
            },
            None => {
        #{app_indent(app_indent(remaining))}
            }
        }
      RUST
    end

    def compile_collection_arm(arm, env, type, shared, value:)
      guard = arm.pattern if arm.pattern.is_a?(Prism::IfNode) || arm.pattern.is_a?(Prism::UnlessNode)
      pattern = guard ? guard.statements.body.first : arm.pattern
      probe, bindings = pattern_probe(pattern, type, env, shared: shared)
      bindings.each_key do |name|
        reject(pattern, "pattern capture #{name} would reassign an existing local") if env.key?(name)
      end
      names = pattern_tuple(bindings.keys.map { |name| "mut #{var(name)}" })
      borrows = bindings.filter_map do |name, binding|
        "let #{var(name)} = &#{var(name)};" if binding.is_a?(Array) && binding.first == :ref
      end
      inner = env.merge(bindings)
      probe, prefix, inner = guarded_pattern_probe(guard, probe, bindings, borrows, inner, env) if guard
      result_type, body = pattern_branch(arm, inner, value: value)
      [probe, names, result_type, [*borrows, prefix, body].compact.join("\n"), inner]
    end

    def guarded_pattern_probe(guard, probe, bindings, borrows, inner, fallthrough)
      yes = inner.dup
      predicate, prefix = with_result_control { app_condition(guard, inner, yes, inner.dup) }
      merge_owned_moves(fallthrough, inner)
      declarations = pattern_tuple(bindings.keys.map { |name| "mut #{var(name)}" })
      values = pattern_tuple(bindings.keys.map { |name| var(name) })
      predicate = "{ #{borrows.join(' ')} #{predicate} }" unless borrows.empty?
      code = "if let Some(#{declarations}) = #{probe} { if #{predicate} { Some(#{values}) } else { None } } else { None }"
      ["{ #{code} }", prefix, yes]
    end

    def pattern_fallback(node, env, value:)
      return ["panic!(\"{}NoMatchingPatternError\", #{runtime_site(node)})", nil, env] unless node.else_clause
      result_type, body = pattern_branch(node.else_clause, env, value: value)
      [body, result_type, env]
    end

    def pattern_branch(arm, env, value:)
      return [nil, with_result_control { app_branch_statements(arm.statements, env) }] unless value
      return [:nil, "()"] if arm.statements.nil?
      with_result_control { app_branch_value(arm.statements, env, arm) }
    end

    # Each probe finishes deconstructing before a guard or body can mutate the subject.
    def pattern_probe(node, type, env, shared: false, captures: true, subject: "r2r_pattern_subject")
      probe = PatternProbe.new([], captures ? {} : nil, env)
      if shared
        probe.steps << "let r2r_pattern_view = #{subject}.borrow();"
        subject = "r2r_pattern_view"
      end
      compile_pattern(node, type, subject, probe)
      values = (probe.bindings || {}).keys.map { |name| var(name) }
      probe.steps << "Some(#{pattern_tuple(values)})"
      ["(|| { #{probe.steps.join(' ')} })()", probe.bindings]
    end

    def compile_pattern(node, type, subject, probe)
      case node
      when Prism::LocalVariableTargetNode
        bind_pattern_capture(node, pattern_capture_type(type), "(#{subject}).clone()", probe)
      when Prism::ImplicitNode
        compile_pattern(node.value, type, subject, probe)
      when Prism::CapturePatternNode
        compile_pattern(node.value, type, subject, probe)
        bind_pattern_capture(node.target, pattern_capture_type(type), "(#{subject}).clone()", probe)
      when Prism::PinnedVariableNode
        compile_pin_pattern(node, type, subject, probe)
      when Prism::AlternationPatternNode
        locals = probe.locals.merge(probe.bindings || {})
        left, = pattern_probe(node.left, type, locals, captures: false, subject: subject)
        right, = pattern_probe(node.right, type, locals, captures: false, subject: subject)
        pattern_check(probe.steps, "#{left}.is_some() || #{right}.is_some()")
      else
        compile_structural_pattern(node, type, subject, probe)
      end
    end

    def pattern_capture_type(type)
      # Nested arrays are stored as Vec values. Borrow the snapshot so writes
      # cannot appear to succeed while updating a detached copy of the array.
      base = optional_value?(type) ? type.last : type
      array_type?(base) ? [:ref, type] : type
    end

    def compile_structural_pattern(node, type, subject, probe)
      if optional_value?(type)
        return pattern_check(probe.steps, "(#{subject}).is_none()") if node.is_a?(Prism::NilNode)
        present = "r2r_pattern_item_#{probe.steps.size}"
        probe.steps << "let Some(#{present}) = (#{subject}).as_ref() else { return None; };"
        return compile_structural_pattern(node, type.last, "(*#{present})", probe)
      end
      case node
      when Prism::ArrayPatternNode then compile_array_pattern(node, type, subject, probe)
      when Prism::HashPatternNode then compile_hash_pattern(node, type, subject, probe)
      when Prism::RangeNode then compile_range_pattern(node, type, subject, probe)
      else compile_literal_pattern(node, type, subject, probe)
      end
    end

    def compile_array_pattern(node, type, subject, probe)
      reject(node, "class-qualified array patterns are unsupported") if node.constant
      reject(node, "array pattern requires a typed Array, received #{type_name(type)}") unless array_type?(type) && type.last
      before = node.requireds.size
      after = node.posts.size
      pattern_check(probe.steps, "(#{subject}).len() #{node.rest ? '>=' : '=='} #{before + after}")
      node.requireds.each_with_index do |pattern, index|
        compile_pattern(pattern, type.last, "(#{subject})[#{index}]", probe)
      end
      if node.rest.is_a?(Prism::SplatNode) && node.rest.expression
        rest = "(#{subject})[#{before}..(#{subject}).len() - #{after}].to_vec()"
        bind_pattern_capture(node.rest.expression, type, rest, probe)
      end
      node.posts.each_with_index do |pattern, index|
        compile_pattern(pattern, type.last, "(#{subject})[(#{subject}).len() - #{after - index}]", probe)
      end
    end

    def compile_hash_pattern(node, type, subject, probe)
      reject(node, "class-qualified hash patterns are unsupported") if node.constant
      unless type.is_a?(Array) && type.first == :hash && type[1] && type[2]
        reject(node, "hash pattern requires a typed Hash, received #{type_name(type)}")
      end
      if node.rest.is_a?(Prism::NoKeywordsParameterNode) || (node.elements.empty? && node.rest.nil?)
        pattern_check(probe.steps, "(#{subject}).len() == #{node.elements.size}")
      end
      keys = node.elements.map do |element|
        key_type, key = owned(element.key, {})
        type_mismatch(element.key, type[1], key_type, context: "hash pattern key") unless type[1] == key_type
        part = "r2r_pattern_entry_#{probe.steps.size}"
        probe.steps << "let #{part} = (#{subject}).get(&#{key})?;"
        compile_pattern(element.value, type[2], part, probe)
        key
      end
      compile_hash_rest(node.rest.value, type, subject, keys, probe) if node.rest.is_a?(Prism::AssocSplatNode) && node.rest.value
    end

    def compile_hash_rest(target, type, subject, keys, probe)
      excluded = keys.empty? ? "false" : keys.map { |key| "key == #{key}" }.join(" || ")
      rest = "{ let rest = R2rHash::new((#{subject}).default_value()); for (key, value) in (#{subject}).entries() { if !(#{excluded}) { rest.set(key, value); } } rest }"
      bind_pattern_capture(target, type, rest, probe)
    end

    def compile_range_pattern(node, type, subject, probe)
      reject(node, "range pattern requires an Integer subject and literal Integer bounds") unless type == :int && (node.left || node.right)
      if node.left
        bound = pattern_range_bound(node.left)
        pattern_check(probe.steps, "(#{subject}) >= #{bound}")
      end
      if node.right
        bound = pattern_range_bound(node.right)
        pattern_check(probe.steps, "(#{subject}) #{node.exclude_end? ? '<' : '<='} #{bound}")
      end
    end

    def pattern_range_bound(node)
      reject(node, "pattern range bounds must be literal Integers") unless node.is_a?(Prism::IntegerNode)
      owned(node, {}).last
    end

    def compile_pin_pattern(node, type, subject, probe)
      variable = node.variable
      reject(node, "pins require a scalar local") unless variable.is_a?(Prism::LocalVariableReadNode)
      locals = probe.locals.merge(probe.bindings || {})
      pin_type, = local_value(variable.name, locals, variable)
      pin_base = pin_type.is_a?(Array) && pin_type.first == :ref ? pin_type.last : pin_type
      reject(node, "pins require a scalar local") unless PATTERN_SCALARS.include?(pin_base)
      _, value = owned(variable, locals)
      if optional_value?(type)
        return pattern_check(probe.steps, "(#{subject}).is_none()") if pin_base == :nil
        present = "r2r_pattern_item_#{probe.steps.size}"
        probe.steps << "let Some(#{present}) = (#{subject}).as_ref() else { return None; };"
        return compare_pattern_literal(node, type.last, "(*#{present})", pin_base, value, probe.steps)
      end
      compare_pattern_literal(node, type, subject, pin_base, value, probe.steps)
    end

    def compile_literal_pattern(node, type, subject, probe)
      reject(node, "unsupported pattern #{node.type}") unless PATTERN_LITERALS.any? { |literal| node.is_a?(literal) }
      literal_type, value = owned(node, {})
      compare_pattern_literal(node, type, subject, literal_type, value, probe.steps)
    end

    def compare_pattern_literal(node, type, subject, literal_type, value, steps)
      return pattern_check(steps, "#{type == literal_type}") if type == :nil || literal_type == :nil
      if type != literal_type && [type, literal_type].all? { |item| %i[int float].include?(item) }
        float, integer = type == :float ? [subject, value] : [value, subject]
        return pattern_check(steps, "(#{float}).fract() == 0.0 && (#{float}) >= i64::MIN as f64 && (#{float}) < -(i64::MIN as f64) && (#{float}) as i64 == (#{integer})")
      end
      type_mismatch(node, type, literal_type, context: "pattern literal") unless type == literal_type
      pattern_check(steps, "(#{subject}) == #{value}")
    end

    def bind_pattern_capture(node, type, value, probe)
      return if node.name == :_
      reject(node, "pattern bindings require a case/in arm") unless probe.bindings
      reject(node, "duplicate pattern capture #{node.name}") if probe.bindings.key?(node.name)
      probe.bindings[node.name] = type
      probe.steps << "let #{var(node.name)} = #{value};"
    end

    def pattern_check(steps, predicate)
      steps << "if !(#{predicate}) { return None; }"
    end

    def pattern_tuple(values)
      values.empty? ? "()" : "(#{values.join(', ')},)"
    end
  end
end
