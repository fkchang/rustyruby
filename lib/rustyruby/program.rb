require_relative "compiler"
require_relative "conversions"
require_relative "integer_runtime"
require_relative "phlex_program"

module RustyRuby
  # A deliberately small, checked lowering of executable Ruby scripts.
  class Program
    Result = Struct.new(:source, :mapping, :notes, :ruby_lines, :locations, :dependencies, :package_root, :tests, :definitions, :inspection, :local_types, :class_members, :live_owned, keyword_init: true) do
      def ruby_line_for(rust_line)
        mapping[Integer(rust_line)]
      rescue ArgumentError, TypeError
        nil
      end

      def explain(line, file: nil)
        line = Integer(line)
        if file
          source_path = File.expand_path(file)
          rust_lines = (locations || {}).filter_map do |rust, (path, number)|
            rust if number == line && File.expand_path(path) == source_path
          end
        else
          rust_lines = mapping.filter_map { |rust, ruby| rust if ruby == line }
        end
        return "Ruby line #{line}: no generated Rust mapping." if rust_lines.empty?

        ruby = (file ? File.readlines(file, encoding: "UTF-8") : ruby_lines)[line - 1]&.strip
        source_lines = source.lines
        generated = rust_lines.map { |number| "#{number}: #{source_lines[number - 1].rstrip}" }.join("\n")
        ["Ruby line #{line}: #{ruby}", "Generated Rust:", generated,
         notes[line]].compact.join("\n")
      rescue ArgumentError, TypeError
        "Expected a Ruby source line number."
      end
    end

    def initialize(path, conversions: Conversions.new)
      @path = path
      @compiler = Compiler.new(path)
      @conversions = conversions
    end

    def compile(method_map: nil, sources: nil, effects: nil)
      @ruby_lines = File.readlines(@path, encoding: "UTF-8")
      parsed = (sources || Prism).parse_file(@path)
      if (error = parsed.errors.first)
        raise Unsupported.new(error.message, path: @path, line: error.location.start_line, kind: :syntax)
      end
      statements = parsed.value.statements&.body || []
      if @conversions&.entry_point || application?(statements) || statements.any? { |node|
          @conversions&.statement_rewrite?(node)
        } || plugin_call?(parsed.value)
        require_relative "application"
        return Application.new(@path, conversions: @conversions).compile(method_map: method_map, sources: sources, effects: effects)
      end
      if statements.any? { |statement| statement.is_a?(Prism::ClassNode) }
        raise ArgumentError, "map does not cover Phlex templates" if method_map
        return PhlexProgram.new(@path, @ruby_lines).compile(statements)
      end
      @methods = {}
      @locals = {}
      @notes = {}
      @lines = []
      @mapping = {}
      @parse_site = nil
      @callsites = Hash.new { |hash, key| hash[key] = [] }
      @defined_methods = {}

      statements.grep(Prism::DefNode).each do |method|
        name = @compiler.identifier(method.name, method)
        reject(method, "duplicate method #{name}") if @methods.key?(method.name)
        reject(method, "reserved method name #{name}") if %w[main r2r_integer r2r_integer_invalid puts Integer].include?(name)
        @methods[method.name] = method
      end
      statements.each do |node|
        if node.is_a?(Prism::DefNode)
          @defined_methods[node.name] = true
          next
        end
        case node
        when Prism::LocalVariableWriteNode then assignment(node)
        when Prism::CallNode then output(node)
        else reject(node, "unsupported program statement #{node.type}")
        end
      end
      emit_helpers(method_map)
      main_body = @lines.each_with_index.map { |line, index| [line, @mapping[index + 1]] }
      @lines = []
      @mapping = {}
      emit("#![forbid(unsafe_code)]")
      emit("")
      @helpers.each do |source, method|
        source.lines.each do |line|
          ruby_line = line.include?(".iter().copied().find(") ? method.body.body.first.location.start_line : method.location.start_line
          emit(line.chomp, ruby_line)
        end
        emit("")
      end
      emit("fn main() {")
      main_body.each { |line, origin| emit(line, origin) }
      emit("}")
      if @parse_site
        source = IntegerRuntime.source(path: @path, line: @parse_site[:integer],
          map_line: @parse_site[:map])
        emit("")
        emit_item(source)
      end
      Result.new(source: @lines.join("\n") + "\n", mapping: @mapping,
        notes: @notes, ruby_lines: @ruby_lines)
    end

    private

    def plugin_call?(node)
      return false unless @conversions
      return true if node.is_a?(Prism::CallNode) && node.receiver && @conversions.registered?(node.name)
      node.compact_child_nodes.any? { |child| plugin_call?(child) }
    end

    def requires_application_types?(node)
      return true if node.is_a?(Prism::ArrayNode)
      return true if node.is_a?(Prism::CallNode) && %i[each_line size length].include?(node.name)
      return true if node.is_a?(Prism::CallNode) && node.name == :[] && node.arguments&.arguments&.length == 2
      return true if node.is_a?(Prism::CallNode) && %i[split chars capitalize tr squeeze delete_prefix delete_suffix].include?(node.name)
      return true if node.is_a?(Prism::CallNode) &&
        %i[each each_slice each_cons with_index to_enum enum_for flat_map collect_concat min_by max_by collect].include?(node.name)
      return true if node.is_a?(Prism::CallNode) && node.name == :map && !node.block
      return true if node.is_a?(Prism::YieldNode) || node.is_a?(Prism::BlockParameterNode)
      return true if node.is_a?(Prism::CallNode) && node.receiver.nil? && node.name == :block_given?
      return true if node.is_a?(Prism::MultiWriteNode) || node.is_a?(Prism::MatchPredicateNode)
      return true if node.is_a?(Prism::CallNode) &&
        %i[push pop shift unshift delete delete_at clear []= merge! update replace store delete_if keep_if].include?(node.name)
      return true if node.is_a?(Prism::CallNode) && %i[tap then yield_self].include?(node.name)
      return true if node.is_a?(Prism::RegularExpressionNode) || node.is_a?(Prism::InterpolatedRegularExpressionNode)
      return true if node.is_a?(Prism::CallNode) && %i[match? scan =~ !~].include?(node.name)
      # A dynamic method name is not a Symbol value for type inference.
      # Keep the search compiler's diagnostic on the unsupported predicate.
      if node.is_a?(Prism::CallNode) && node.name == :send && !node.block &&
          node.arguments&.arguments&.one? && node.arguments.arguments.first.is_a?(Prism::SymbolNode)
        return node.receiver && requires_application_types?(node.receiver)
      end
      node.is_a?(Prism::CaseNode) || node.is_a?(Prism::CaseMatchNode) || node.is_a?(Prism::BreakNode) || node.is_a?(Prism::InterpolatedStringNode) || node.is_a?(Prism::RangeNode) || node.is_a?(Prism::FloatNode) || node.is_a?(Prism::SymbolNode) || node.is_a?(Prism::HashNode) || node.is_a?(Prism::KeywordHashNode) || node.is_a?(Prism::ModuleNode) ||
        node.is_a?(Prism::OptionalParameterNode) || node.is_a?(Prism::RequiredKeywordParameterNode) || node.is_a?(Prism::OptionalKeywordParameterNode) ||
        node.is_a?(Prism::LocalVariableOperatorWriteNode) ||
        (node.is_a?(Prism::CallNode) && (node.safe_navigation? || node.name == :nil?)) ||
        node.is_a?(Prism::LocalVariableOrWriteNode) || node.is_a?(Prism::LocalVariableAndWriteNode) ||
        node.is_a?(Prism::IndexOrWriteNode) || node.is_a?(Prism::IndexAndWriteNode) || node.is_a?(Prism::AndNode) ||
        (node.is_a?(Prism::OrNode) && !(node.left.is_a?(Prism::CallNode) && !node.left.receiver && node.right.is_a?(Prism::StringNode))) ||
        (node.is_a?(Prism::ConstantReadNode) && %i[File Dir Time Date ENV JSON Set].include?(node.name)) ||
        (node.is_a?(Prism::CallNode) && %i[p pp print gets rand sample shuffle to_set + % << to_f to_i to_s rjust upcase downcase strip sub gsub center ljust include? join each_with_index times upto sum count any? all? none? even? odd? zero? positive? abs clamp between? floor ceil filter filter_map compact compact! detect uniq reverse sort take first last min max reduce inject tally partition each_with_object flatten zip].include?(node.name)) ||
        (node.is_a?(Prism::CallNode) && node.name == :map && node.block.is_a?(Prism::BlockArgumentNode)) ||
        (node.is_a?(Prism::ConstantReadNode) && %i[Hash Result Random].include?(node.name)) ||
        node.compact_child_nodes.any? { |child| requires_application_types?(child) }
    end

    def application?(statements)
      return true if statements.any? do |node|
        (node.is_a?(Prism::CallNode) && !node.receiver && node.name == :require &&
          node.arguments&.arguments&.first.is_a?(Prism::StringNode) &&
          node.arguments.arguments.first.unescaped != "phlex") ||
          node.is_a?(Prism::ConstantWriteNode) || node.is_a?(Prism::WhileNode) || node.is_a?(Prism::UntilNode) || node.is_a?(Prism::CaseNode) ||
          (node.is_a?(Prism::CallNode) && !node.receiver && node.name == :loop && node.block) ||
          (node.is_a?(Prism::CallNode) && %i[require_relative rust_import each with_index].include?(node.name))
      end
      return true if statements.any? { |n| requires_application_types?(n) }
      return true if statements.any? { |n| n.is_a?(Prism::ClassNode) && !n.superclass }
      return true if statements.count { |node| node.is_a?(Prism::ClassNode) } > 1
      statements.grep(Prism::DefNode).any? do |method|
        first = method.body.body.first if method.body.is_a?(Prism::StatementsNode)
        !(first.is_a?(Prism::CallNode) && first.name == :find)
      end
    end

    def emit(line, ruby_line = nil)
      @lines << line
      @mapping[@lines.size] = ruby_line if ruby_line
    end

    def emit_item(source)
      source.lines.each { |line| emit(line.chomp) }
      emit("")
    end

    def emit_helpers(method_map)
      @helpers = []
      @methods.each do |name, method|
        callsites = @callsites.fetch(name, [])
        reject(method, "cannot infer parameter types without a call") if callsites.empty?
        types = callsites.first
        reject(method, "conflicting argument types for #{name}") unless callsites.all? { |args| args == types }
        reject(method, "expected a search method with one [i64] parameter") unless types.count("[i64]") == 1
        source = @compiler.compile_search_method(method, param_types: types)
        if method_map
          method_map.define(name, [@path, method.location.start_line])
          method_map.signature(name, types.map { |t| t == "[i64]" ? "Array<Integer>" : "Integer" }, "Optional<Integer>")
          method_map.link(nil, name)
        end
        @helpers << [source, method]
        predicate = method.body.body.first
        find_line = predicate.location.start_line
        @notes[find_line] = "Types: collection &[i64], element i64, result Option<i64>. The helper borrows the input slice so the caller retains its Vec<i64>; iter().copied() yields values without moving the collection."
      end
    end

    def assignment(node)
      reject(node, "nested assignment is unsupported") unless node.depth == 0
      name = @compiler.identifier(node.name, node)
      reject(node, "reserved local name #{name}") if %w[r2r_integer r2r_integer_invalid].include?(name) || @methods.key?(node.name)
      @in_assignment = true
      type, expression = expression(node.value)
      @in_assignment = false
      reject(node, "cannot assign #{type}") unless %w[i64 str [i64]].include?(type)
      if type == "[i64]" && node.value.is_a?(Prism::LocalVariableReadNode)
        reject(node, "array aliasing is unsupported")
      end
      reject(node, "cannot change local type") if @locals.key?(node.name) && @locals[node.name] != type
      @locals[node.name] = type
      emit("    let #{name}: #{rust_type(type)} = #{expression};", node.location.start_line)
    end

    def output(node)
      if node.receiver.is_a?(Prism::ArrayNode)
        reject(node, "unsupported call #{node.name} on an array literal (load a conversion with --plugin)")
      end
      reject(node, "expected puts with one argument") unless bare_call?(node, :puts) && args(node).size == 1
      argument = args(node).first
      type, code = expression(argument)
      line = node.location.start_line
      case type
      when "[i64]" then emit("    for value in #{code}.iter() { println!(\"{}\", value); }", line)
      when "i64", "str" then emit("    println!(\"{}\", #{code});", line)
      when "Option<i64>" then emit("    match #{code} { Some(value) => println!(\"{}\", value), None => println!(\"\"), }", line)
      when "Option<i64>||str"
        option, fallback = code
        emit("    match #{option} {", line)
        emit("        Some(value) => println!(\"{}\", value),", line)
        emit("        None => println!(\"{}\", #{fallback}),", line)
        emit("    }", line)
      else reject(argument, "cannot print #{type}")
      end
    end

    def expression(node)
      case node
      when Prism::StringNode then ["str", rust_string(node)]
      when Prism::IntegerNode
        reject(node, "integer outside i64 range") unless (-(2**63)...2**63).cover?(node.value)
        ["i64", "#{node.value}_i64"]
      when Prism::LocalVariableReadNode
        reject(node, "unknown local #{node.name}") unless node.depth == 0 && @locals.key?(node.name)
        [@locals.fetch(node.name), @compiler.identifier(node.name, node)]
      when Prism::OrNode
        left_type, left = expression(node.left)
        right_type, right = expression(node.right)
        reject(node, "expected search result || string") unless left_type == "Option<i64>" && right_type == "str"
        ["Option<i64>||str", [left, right]]
      when Prism::CallNode
        return argv_map(node) if node.name == :map
        method_call(node)
      else reject(node, "unsupported expression #{node.type}")
      end
    end

    def argv_map(node)
      reject(node, "ARGV.map must be assigned to a local") unless @in_assignment
      unless node.receiver.is_a?(Prism::ConstantReadNode) && node.receiver.name == :ARGV &&
          args(node).empty? && node.block.is_a?(Prism::BlockNode)
        reject(node, "expected ARGV.map with a block")
      end
      reject(node, "only one ARGV.map is supported") if @parse_site
      block = node.block
      params = block.parameters
      unless params.is_a?(Prism::BlockParametersNode) && params.locals.empty? &&
          params.parameters&.requireds&.size == 1 && params.parameters.compact_child_nodes.size == 1
        reject(block, "expected one block parameter")
      end
      param = params.parameters.requireds.first
      reject(param, "expected a simple block parameter") unless param.is_a?(Prism::RequiredParameterNode)
      arg = @compiler.identifier(param.name, param)
      reject(param, "reserved block parameter") if %w[r2r_integer r2r_integer_invalid].include?(arg)
      body = block.body&.body
      reject(block, "expected Integer(block parameter)") unless body&.size == 1
      integer = body.first
      unless bare_call?(integer, :Integer) && args(integer).size == 1 &&
          args(integer).first.is_a?(Prism::LocalVariableReadNode) &&
          args(integer).first.name == param.name && args(integer).first.depth == 0
        reject(integer, "expected Integer(block parameter)")
      end
      @parse_site = {integer: integer.location.start_line, map: node.location.start_line}
      ["[i64]", "std::env::args().skip(1).map(|#{arg}| r2r_integer(#{arg}.as_str())).collect()"]
    end

    def method_call(node)
      if node.receiver.is_a?(Prism::ArrayNode)
        reject(node, "unsupported call #{node.name} on an array literal (load a conversion with --plugin)")
      end
      reject(node, "unsupported or undefined call #{node.name}") unless node.receiver.nil? && !node.block && @defined_methods[node.name]
      types, values = args(node).map { |arg| expression(arg) }.transpose
      types ||= []
      values ||= []
      reject(node, "unsupported method argument types") unless types.all? { |type| %w[i64 [i64]].include?(type) }
      @callsites[node.name] << types
      values = values.zip(types).map { |value, type| type == "[i64]" ? "&#{value}" : value }
      ["Option<i64>", "#{@compiler.identifier(node.name, node)}(#{values.join(', ')})"]
    end

    def args(node)
      node.arguments&.arguments || []
    end

    def bare_call?(node, name)
      node.is_a?(Prism::CallNode) && node.name == name && node.receiver.nil? && !node.block
    end

    def rust_type(type)
      {"str" => "&str", "i64" => "i64", "[i64]" => "Vec<i64>"}.fetch(type)
    end

    def rust_string(node)
      text = node.unescaped
      reject(node, "expected printable ASCII string") unless text.ascii_only? && text.match?(/\A[ -~]*\z/)
      '"' + text.gsub(/["\\]/) { |char| "\\#{char}" } + '"'
    end

    def reject(node, reason)
      raise Unsupported.new(reason, path: @path, line: node.location.start_line)
    end
  end
end
