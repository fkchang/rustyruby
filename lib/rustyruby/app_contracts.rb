module RustyRuby
  module AppContracts
    Contract = Data.define(:inputs, :result)
    SCALARS = { "Integer" => :int, "String" => :string, "Float" => :float,
                "Symbol" => :symbol, "bool" => :bool, "nil" => :nil }.freeze

    def collect_contracts(parsed)
      comments = {}
      parsed.comments.each do |comment|
        loc = comment.location
        next unless loc.start_line_slice.strip.empty? && loc.slice.match?(/\A#\s*@(rbs|rustyruby)\b/)
        comments[loc.start_line] = loc.slice.sub(/\A#\s*/, "").strip
      end
      return if comments.empty?

      parsed.value.breadth_first_search do |node|
        if node.is_a?(Prism::DefNode)
          line = node.location.start_line - 1
          notes = []
          while comments.key?(line)
            notes.unshift(comments.fetch(line))
            line -= 1
          end
          @contracts[node] = parse_contract(node, notes) unless notes.empty?
        end
        false
      end
    end

    def parse_contract(method, notes)
      reject(method, "@rbs on initialize is unsupported") if method.name == :initialize
      begin
        require "rbs"
      rescue LoadError
        reject(method, "inline contracts require the rbs gem. Install rbs or add it to your Gemfile")
      end
      reject(method, "inline contracts require rbs 4 or newer") if RBS::VERSION.to_i < 4
      signatures, hints = notes.partition { |note| note.start_with?("@rbs") }
      reject(method, "expected one @rbs method signature") unless signatures.one?
      signature = parse_method_signature(method, signatures.first.delete_prefix("@rbs").strip)
      fn = signature.type
      params = helper_parameters(method)
      unless signature.type_params.empty? && !signature.block && fn.is_a?(RBS::Types::Function) &&
          fn.optional_positionals.empty? && !fn.rest_positionals && fn.trailing_positionals.empty? &&
          !fn.has_keyword? && !method.parameters&.block &&
          params.all? { |p| p.is_a?(Prism::RequiredParameterNode) }
        reject(method, "@rbs supports required positional parameters only")
      end
      inputs = fn.required_positionals.map { |p| contract_type(method, p.type) }
      reject(method, "@rbs parameter count differs from #{method.name}") unless params.size == inputs.size
      hints.each { |hint| verify_borrow(method, params, inputs, hint) }
      Contract.new(inputs, contract_type(method, fn.return_type))
    end

    def parse_method_signature(method, source)
      RBS::Parser.parse_method_type(source, require_eof: true) || reject(method, "empty @rbs signature")
    rescue RBS::ParsingError => error
      reject(method, "invalid @rbs signature: #{error.message}")
    end

    def contract_type(method, type)
      scalar = SCALARS[type.to_s]
      symbol_value("") if scalar == :symbol
      return scalar if scalar
      if type.is_a?(RBS::Types::Optional)
        return [:option, contract_type(method, type.type)]
      end
      if type.is_a?(RBS::Types::ClassInstance)
        args = type.args.map { |arg| contract_type(method, arg) }
        case type.name.to_s
        when "Array"
          return [:vec, args.first] if args.one?
        when "Hash"
          if args.size == 2 && %i[int symbol string].include?(args.first) && hash_value_type?(args.last)
            return [:hash, *args, false]
          end
        end
      end
      reject(method, "unsupported @rbs type #{type}")
    end

    # A positive list keeps aliases, forwarding, captures and unknown calls
    # out of the proof. A read may return a scalar or an independent copy.
    def verify_borrow(method, params, inputs, hint)
      name = hint[/\A@rustyruby\s+borrow:\s*(\w+)\z/, 1]
      index = params.index { |p| p.name.to_s == name }
      reject(method, "expected @rustyruby borrow: parameter") unless index
      type = inputs[index]
      calls = case type
      when :string then %i[length empty? chars start_with? end_with? include? == !=]
      when Array
        case type.first
        when :vec then %i[length empty? sum]
        when :hash then %i[length empty? key?]
        end
      end
      reject(method, "unsupported borrow type for #{name}") unless calls
      check_loan(method.body, name.to_sym, calls) if method.body
    end

    def check_loan(node, name, calls)
      if node.is_a?(Prism::CallNode) && node.receiver.is_a?(Prism::LocalVariableReadNode) &&
          node.receiver.name == name && calls.include?(node.name) && !node.block && node.receiver.depth.zero?
        args(node).each { |arg| check_loan(arg, name, calls) }
        return
      end
      if node.respond_to?(:name) && node.name == name && !node.is_a?(Prism::CallNode)
        reject(node, "cannot verify read-only borrow of #{name}", kind: :ownership)
      end
      node.compact_child_nodes.each { |child| check_loan(child, name, calls) }
    end

    def compile_unused_contracts
      @methods.each_value do |method|
        contract = @contracts[method]
        next unless contract && !@helper_signatures&.key?(method.name)
        @runtime[:hash] ||= AppHashes::HASH_RUNTIME if contract.inputs.flatten.include?(:hash)
        @helper_signatures ||= {}
        @helper_compiling ||= []
        types = contract.inputs.map { |t| %i[int float bool].include?(t) ? t : [:ref, t] }
        @helper_signatures[method.name] = types
        compile_app_helper(method, helper_parameters(method), types)
      end
    end

    def check_contract_inputs(method, values)
      contract = @contracts[method]
      return unless contract
      contract.inputs.zip(values).each do |expected, (actual, _, node)|
        actual = actual.last if actual.is_a?(Array) && actual.first == :ref
        fill_contract_type(actual, expected)
        type_mismatch(node, expected, actual, context: "@rbs argument to #{method.name}") unless actual == expected
      end
    end

    def fill_contract_type(actual, expected)
      return unless actual.is_a?(Array) && expected.is_a?(Array) && actual.first == expected.first
      case actual.first
      when :vec then actual[1] ||= expected[1]
      when :hash then fill_hash_type(actual, expected)
      end
    end

    def check_contract_result(method, result)
      contract = @contracts[method]
      return unless contract
      fill_contract_type(result, contract.result)
      return if contract.result == result
      type_mismatch(method, contract.result, result, context: "@rbs return from #{method.name}")
    end
  end
end
