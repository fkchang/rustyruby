module RustyRuby
  module TestProgram
    def compile_tests
      @test_metadata = []
      items = @test_definitions.flat_map do |kind, node|
        kind == :spec ? compile_spec_group(node, []) : compile_test_class(node)
      end
      raise Unsupported, "#{@path}: no Minitest tests found" if items.empty?
      items
    end

    def compile_test_class(klass)
      reject(klass, "expected a simple test class name") unless klass.constant_path.is_a?(Prism::ConstantReadNode)
      groups = [test_group(klass, klass.constant_path.name.to_s)]
      (klass.body&.body || []).map do |method|
        reject(method, "expected def test_name without parameters") unless method.is_a?(Prism::DefNode) &&
          !method.receiver && method.name.to_s.match?(/\Atest_\w+\z/) && helper_parameters(method).empty?
        compile_test(method, "#{klass.constant_path.name}__#{method.name}", groups,
                     method.name.to_s, method.body&.body || [])
      end
    end

    def compile_spec_group(node, parents)
      description, body = spec_block(node)
      groups = parents + [test_group(node, description)]
      body.flat_map do |child|
        unless child.is_a?(Prism::CallNode) && !child.receiver && %i[describe it].include?(child.name)
          reject(child, "spec groups support only describe and it; hooks, let, and subject are not supported")
        end
        if child.name == :describe
          compile_spec_group(child, groups)
        else
          label, statements = spec_block(child)
          compile_test(child, "r2r_spec_#{@test_metadata.length}", groups, label, statements)
        end
      end
    end

    def spec_block(node)
      values = args(node)
      block = node.block
      unless values.one? && values.first.is_a?(Prism::StringNode) && !values.first.unescaped.empty? &&
          block.is_a?(Prism::BlockNode) && !block.parameters && !node.safe_navigation?
        reject(node, "#{node.name} requires one nonempty literal string and a block without parameters")
      end
      reject(node, "expected a simple spec block") unless block.body.nil? || block.body.is_a?(Prism::StatementsNode)
      [values.first.unescaped, block.body&.body || []]
    end

    def test_group(node, description)
      {id: [*location_for(node), node.location.start_offset], description: description}
    end

    def compile_test(node, name, groups, description, statements)
      @test_metadata << {name: name, groups: groups, description: description, location: location_for(node)}
      env = {}
      body = statements.map { |part| test_assertion(part, env) || statement(part, env) }
      @effects&.example(statements)
      "#[test]\nfn #{name}() {\n#{body.join("\n")}\n}"
    end

    def test_assertion(node, env)
      return unless node.is_a?(Prism::CallNode)
      if !node.receiver && %i[assert refute assert_equal].include?(node.name)
        values = args(node)
        @effects&.assertion(node)
        equal = node.name == :assert_equal
        reject(node, "unexpected assertion arguments") unless !node.block && values.size == (equal ? 2 : 1)
        return test_comparison(node, values, env, negate: false) if equal
        type, value = owned(values.first, env)
        reject(node, "expected boolean assertion") unless type == :bool
        path = rust_string(location_for(node).join(":"))
        return mark(node, "assert!(#{'!' if node.name == :refute}(#{value}), \"{}\", #{path});")
      end
      return unless %i[must_equal wont_equal].include?(node.name)
      wrapper = node.receiver
      unless wrapper.is_a?(Prism::CallNode) && !wrapper.receiver && wrapper.name == :_ &&
          args(wrapper).one? && !wrapper.block && args(node).one? && !node.block && !node.safe_navigation?
        reject(node, "expected _(actual).#{node.name}(expected)")
      end
      @effects&.assertion(node, wrapper)
      test_comparison(node, [args(node).first, args(wrapper).first], env, negate: node.name == :wont_equal, actual_first: true)
    end

    def test_comparison(node, values, env, negate:, actual_first: false)
      terms = equality_terms(values.map { |value| owned(value, env) })
      reject(node, "assert_equal type mismatch") unless terms.first.first == terms.last.first
      path = rust_string(location_for(node).join(":"))
      assertion = negate ? "assert_ne" : "assert_eq"
      if actual_first
        mark(node, "{ let r2r_actual = #{terms.last.last}; let r2r_expected = #{terms.first.last}; #{assertion}!(r2r_expected, r2r_actual, \"{}\", #{path}); }")
      else
        mark(node, "#{assertion}!(#{terms.first.last}, #{terms.last.last}, \"{}\", #{path});")
      end
    end
  end
end
