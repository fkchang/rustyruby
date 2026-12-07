module Ruby2Rust
  module TestProgram
    def compile_tests
      items = @test_classes.flat_map do |klass|
        reject(klass, "expected a simple test class name") unless klass.constant_path.is_a?(Prism::ConstantReadNode)
        (klass.body&.body || []).map do |method|
          reject(method, "expected def test_name without parameters") unless method.is_a?(Prism::DefNode) &&
            !method.receiver && method.name.to_s.match?(/\Atest_\w+\z/) && helper_parameters(method).empty?
          env = {}
          body = (method.body&.body || []).map do |node|
            next statement(node, env) unless node.is_a?(Prism::CallNode) && !node.receiver && %i[assert refute assert_equal].include?(node.name)
            values = args(node)
            equal = node.name == :assert_equal
            reject(node, "unexpected assertion arguments") unless !node.block && values.size == (equal ? 2 : 1)
            terms = values.map { |arg| owned(arg, env) }
            path = rust_string(location_for(node).join(":"))
            if equal
              terms = equality_terms(terms)
              reject(node, "assert_equal type mismatch") unless terms.first.first == terms.last.first
              mark(node, "assert_eq!(#{terms[0].last}, #{terms[1].last}, \"{}\", #{path});")
            else
              reject(node, "expected boolean assertion") unless terms.first.first == :bool
              mark(node, "assert!(#{'!' if node.name == :refute}(#{terms.first.last}), \"{}\", #{path});")
            end
          end
          "#[test]\nfn #{klass.constant_path.name}__#{method.name}() {\n#{body.join("\n")}\n}"
        end
      end
      raise Unsupported, "#{@path}: no Minitest tests found" if items.empty?
      items
    end
  end
end
