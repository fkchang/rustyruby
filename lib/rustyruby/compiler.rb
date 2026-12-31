require "prism"

module RustyRuby
  class Unsupported < StandardError
    LABELS = {syntax: "Syntax error", type_mismatch: "Type mismatch", missing_value: "Missing-value check", unsupported: "Unsupported feature", ownership: "Ownership error"}.freeze
    attr_reader :detail, :path, :line, :kind, :offset, :repair

    def initialize(detail, path: nil, line: nil, offset: nil, kind: :unsupported, rendered: false, repair: nil)
      @repair = repair
      @detail, @path, @line, @kind, @offset = detail, path, line, kind, offset
      message = rendered || kind == :unsupported ? detail : "#{LABELS.fetch(kind)}: #{detail}"
      super(path && line ? "#{path}:#{line}: #{message}" : message)
    end
  end

  class Compiler
    def initialize(path)
      @path = path
    end

    def compile(param_type: "i64", param_types: nil)
      parsed = Prism.parse_file(@path)
      error = parsed.errors.first
      reject(error, error.message) if error
      mod = single(parsed.value.statements, parsed.value)
      reject(mod, "expected one module") unless mod.is_a?(Prism::ModuleNode)
      reject(mod.constant_path, "expected a plain module name") unless mod.constant_path.is_a?(Prism::ConstantReadNode)
      method = single(mod.body, mod)
      unless method.is_a?(Prism::DefNode) && method.receiver.is_a?(Prism::SelfNode)
        reject(method, "expected def self.method")
      end
      name = identifier(method.name, method)
      expr = single(method.body, method)
      compile_ordered(method, name, expr, param_types || [param_type])
    end

    # Program lowering infers argument types at the call site, then uses the
    # same checked search translation as the library compiler.
    def compile_search_method(method, param_types:)
      reject(method, "expected a top-level method") unless method.is_a?(Prism::DefNode) && !method.receiver
      name = identifier(method.name, method)
      expr = single(method.body, method)
      compile_ordered(method, name, expr, param_types)
    end

    def identifier(name, node)
      # Conservative subset. Raw identifiers handle Rust keywords, except these reserved forms.
      text = name.to_s
      reject(node, "unsupported identifier #{text}") unless text.match?(/\A[a-z][a-z0-9_]*\z/) &&
        !%w[self super crate].include?(text)
      keywords = %w[as async await break const continue dyn else enum extern false fn for gen if impl in let loop
                    match mod move mut pub ref return static struct trait true type unsafe use where while abstract
                    become box do final macro override priv try typeof unsized virtual yield union]
      keywords.include?(text) ? "r##{text}" : text
    end

    private

    def compile_ordered(method, name, expr, types)
      reject(method, "expected an array of parameter types") unless types.is_a?(Array)
      params = method.parameters
      unless params && params.compact_child_nodes.size == params.requireds.size &&
          !params.requireds.empty? && params.requireds.all? { |param| param.is_a?(Prism::RequiredParameterNode) }
        reject(method, "expected required positional parameters")
      end
      unless params.requireds.size == types.size
        reject(method, "parameter count mismatch (method: #{params.requireds.size}, supplied types: #{types.size})")
      end
      arguments = params.requireds.zip(types).map do |param, type|
        reject(param, "unsupported parameter type #{type}") unless %w[i64 [i64]].include?(type)
        [param.name, identifier(param.name, param), type]
      end
      if types == ["i64"]
        return classifier(expr, name, arguments.first[1], arguments.first[0])
      end
      slices = arguments.select { |_, _, type| type == "[i64]" }
      reject(method, "expected one [i64] parameter") unless slices.size == 1
      slice = slices.first
      signature = arguments.map { |_, rust_name, type| "#{rust_name}: #{type == '[i64]' ? '&[i64]' : 'i64'}" }.join(", ")
      scalars = arguments.select { |_, _, type| type == "i64" }.to_h { |ruby_name, rust_name, _| [ruby_name, rust_name] }
      collection_search(expr, name, slice[1], slice[0], signature: signature, scalars: scalars)
    end

    def required_parameter(params, owner)
      unless params && params.compact_child_nodes.size == 1 && params.requireds.first.is_a?(Prism::RequiredParameterNode)
        reject(owner, "expected one required parameter")
      end
      params.requireds.first
    end

    def reads?(node, name)
      node.is_a?(Prism::LocalVariableReadNode) && node.name == name
    end

    def collection_search(expr, name, arg, ruby_arg, signature:, scalars:)
      unless expr.is_a?(Prism::CallNode) && expr.name == :find && reads?(expr.receiver, ruby_arg) &&
          !expr.arguments && expr.block.is_a?(Prism::BlockNode)
        reject(expr, "expected find on the collection parameter with one block")
      end
      block = expr.block
      params = block.parameters
      unless params.is_a?(Prism::BlockParametersNode) && params.locals.empty?
        reject(block, "expected an explicit block parameter")
      end
      item = required_parameter(params.parameters, params)
      binding = identifier(item.name, item)
      predicate = single(block.body, block)
      unless predicate.is_a?(Prism::CallNode) && reads?(predicate.receiver, item.name) &&
          predicate.receiver.depth == 0 &&
          %i[== != < <= > >=].include?(predicate.name) && !predicate.block &&
          predicate.arguments&.arguments&.size == 1
        reject(predicate, "expected block parameter compared to an i64 value")
      end
      limit = predicate.arguments.arguments.first
      rhs = if i64_literal?(limit)
        limit.value
      elsif limit.is_a?(Prism::LocalVariableReadNode) && limit.depth == 1 && scalars.key?(limit.name)
        scalars.fetch(limit.name)
      else
        reject(limit, "expected an i64 literal or outer i64 parameter")
      end
      ["pub fn #{name}(#{signature}) -> Option<i64> {",
       "    #{arg}.iter().copied().find(|&#{binding}| #{binding} #{predicate.name} #{rhs})",
       "}"].join("\n")
    end

    def i64_literal?(node)
      node.is_a?(Prism::IntegerNode) && (-(2**63)...2**63).cover?(node.value)
    end

    def classifier(expr, name, arg, ruby_arg)
      reject(expr, "expected case on the parameter") unless expr.is_a?(Prism::CaseNode) && reads?(expr.predicate, ruby_arg)
      arms = expr.conditions.map do |branch|
        range = branch.conditions.first
        unless branch.conditions.size == 1 && range.is_a?(Prism::RangeNode) && range.operator_loc.slice == ".."
          reject(branch, "expected one inclusive integer range")
        end
        lo, hi = [range.left, range.right].map do |bound|
          unless i64_literal?(bound)
            reject(range, "expected i64 range bounds")
          end
          bound.value
        end
        reject(range, "descending range") if lo > hi
        "#{lo}..=#{hi} => #{literal(branch)},"
      end
      reject(expr, "expected else") unless expr.else_clause
      arms << "_ => #{literal(expr.else_clause)},"
      ["pub fn #{name}(#{arg}: i64) -> &'static str {", "    match #{arg} {",
       *arms.map { |arm| "        #{arm}" }, "    }", "}"].join("\n")
    end

    def single(statements, parent)
      reject(statements || parent, "expected exactly one statement") unless statements.nil? || statements.is_a?(Prism::StatementsNode)
      body = statements&.body || []
      reject(body[1] || parent, "expected exactly one statement") unless body.size == 1
      body.first
    end

    def literal(branch)
      node = single(branch.statements, branch)
      reject(node, "expected a string literal, got #{node.type}") unless node.is_a?(Prism::StringNode)
      text = node.unescaped
      reject(node, "expected printable ASCII") unless text.ascii_only? && text.match?(/\A[ -~]*\z/)
      '"' + text.gsub(/["\\]/) { |char| "\\#{char}" } + '"'
    end

    def reject(node, reason)
      raise Unsupported.new(reason, path: @path, line: node.location.start_line)
    end
  end
end
