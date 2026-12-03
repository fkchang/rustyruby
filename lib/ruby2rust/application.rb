require "set"
require_relative "app_rules"
require_relative "app_native"
require_relative "app_data"
require_relative "app_views"
require_relative "conversions"

module Ruby2Rust
  # A compilation unit shares types, declarations and source locations across
  # the Ruby entry point, its ordinary methods, and its rendering components.
  class Application
    include AppRules
    include AppNative
    include AppData
    include AppViews

    # Keep the source for each generated line until Prism has parsed the
    # complete replacement, including any do/end spanning several lines.
    class StatementEmitter
      attr_reader :lines, :origins

      def initialize(application, env, call)
        @application = application
        @lines = []
        @origins = []
        @env = env
        @call = call
      end

      def call(origin, source)
        @application.send(:rewrite_origin, origin, @call)
        unless source.is_a?(String) && !source.strip.empty? && !source.include?("\n") && !source.include?("\r")
          reject(origin, "statement rewrite must emit one nonempty Ruby source line at a time")
        end
        @origins << @application.send(:location_for, origin)
        @lines << source
        self
      end

      def reject(origin, message)
        @application.send(:reject, @application.send(:rewrite_origin, origin, @call), message)
      end

      def fresh_name(prefix)
        @application.send(:fresh_identifier, prefix, @env, constant: false)
      end

      def fresh_constant(prefix)
        @application.send(:fresh_identifier, prefix, @env, constant: true)
      end
    end

    def initialize(path, conversions: Conversions.new)
      @path = path
      @conversions = conversions || Conversions.new
      @loaded = Set.new
      @locations = {}.compare_by_identity
      @source_origins = {}.compare_by_identity
      @rewrite_stack = []
      @reserved_locals = Set.new
      @reserved_constants = Set.new
      @methods = {}
      @components = {}
      @records = {}
      @functions = {}
      @views = {}
      @runtime = {}
      @origins = []
      @native_imports = {}
      @dependencies = {}
    end

    def compile
      main = []
      env = {}
      load_file(@path) do |node|
        case node
        when Prism::CallNode
          main << top_level_statement(node, env)
        when Prism::DefNode
          reject(node, "expected a unique top-level method") if node.receiver || @methods.key?(node.name)
          @methods[node.name] = node
        when Prism::ConstantWriteNode then declare_record(node)
        when Prism::ClassNode
          name = node.constant_path
          unless name.is_a?(Prism::ConstantReadNode) && node.superclass&.slice == "Phlex::HTML"
            reject(node, "expected a Phlex::HTML subclass")
          end
          reject(node, "duplicate class #{name.name}") if @components.key?(name.name) || @records.key?(name.name) || @native_imports.key?(name.name)
          @components[name.name] = node
        else main << statement(node, env)
        end
      end
      records = @records.map do |name, record|
        reject(record[:node], "cannot infer fields for #{name} without a constructor call") unless record[:types]
        fields = record[:fields].zip(record[:types]).map { |f, t| "f_#{f}: #{rust_type(t)}" }
        "#[derive(Clone)]\nstruct R_#{name} { #{fields.join(', ')} }"
      end
      @runtime[:html_text] = PhlexProgram::HTML_TEXT unless @views.empty?
      sources = ["#![forbid(unsafe_code)]", "#![allow(non_snake_case, non_camel_case_types, unused_variables, unused_parens, unused_mut)]",
                 *records, *@runtime.values, *@functions.values, *@views.values, "fn main() {\n#{main.join("\n")}\n}"]
      result(sources.join("\n\n"))
    end

    private

    def load_file(path, cause = nil, &consume)
      real = File.realpath(path)
      return unless @loaded.add?(real)
      parsed = Prism.parse_file(path)
      error = parsed.errors.first
      raise Unsupported, "#{path}:#{error.location.start_line}: #{error.message}" if error
      locate = lambda do |node|
        @locations[node] = path
        node.compact_child_nodes.each { |child| locate.call(child) }
      end
      locate.call(parsed.value)
      reserve_source_names(parsed.value)
      parsed.value.statements.body.each do |node|
        if node.is_a?(Prism::CallNode) && !node.receiver && %i[require require_relative].include?(node.name)
          arg = args(node).first
          reject(node, "expected a literal require path") unless !node.block && args(node).size == 1 && arg.is_a?(Prism::StringNode)
          if node.name == :require_relative
            file = arg.unescaped
            file += ".rb" if File.extname(file).empty?
            load_file(File.expand_path(file, File.dirname(real)), node, &consume)
          elsif arg.unescaped != "phlex"
            reject(node, "unsupported library #{arg.unescaped}")
          end
        else
          consume.call(node)
        end
      end
    rescue Errno::ENOENT => error
      raise unless cause
      reject(cause, error.message)
    end

    def declare_record(node)
      call = node.value
      unless call.is_a?(Prism::CallNode) && call.receiver.is_a?(Prism::ConstantReadNode) &&
          call.receiver.name == :Data && call.name == :define && !call.block
        reject(node, "expected Data.define with literal fields")
      end
      fields = args(call).map do |arg|
        reject(arg, "expected a simple field symbol") unless arg.is_a?(Prism::SymbolNode) && arg.unescaped.match?(/\A[a-z_][a-z0-9_]*\z/)
        arg.unescaped.to_sym
      end
      reject(node, "duplicate record or field") if fields.uniq != fields || @records.key?(node.name) || @components.key?(node.name) || @native_imports.key?(node.name)
      @records[node.name] = {node: node, fields: fields}
    end

    def args(node) = node.arguments&.arguments || []
    def var(name) = "v_#{name}"

    def top_level_statement(node, env)
      return "" if native_import(node)
      statement(node, env)
    end

    def rewrite_origin(node, fallback)
      reject(fallback, "statement rewrite must use a source node") unless
        node.is_a?(Prism::Node) && (@locations.key?(node) || @source_origins.key?(node))
      node
    end

    def location_for(node)
      return @source_origins[node] if @source_origins.key?(node)
      site = node.is_a?(Prism::CallNode) && node.message_loc || node.location
      [@locations.fetch(node, @path), site.start_line]
    end

    def reserve_source_names(node)
      case node
      when Prism::LocalVariableReadNode, Prism::LocalVariableWriteNode,
           Prism::RequiredParameterNode, Prism::OptionalParameterNode,
           Prism::RestParameterNode, Prism::KeywordRestParameterNode
        @reserved_locals << node.name if node.respond_to?(:name) && node.name
      when Prism::ConstantReadNode, Prism::ConstantWriteNode
        @reserved_constants << node.name
      end
      node.compact_child_nodes.each { |child| reserve_source_names(child) }
    end

    def fresh_identifier(prefix, env, constant:)
      unless prefix.is_a?(String) || prefix.is_a?(Symbol)
        raise ArgumentError, "fresh identifier prefix must be a String or Symbol"
      end
      prefix = prefix.to_s
      valid = constant ? /\A[A-Z][a-zA-Z0-9_]*\z/ : /\A[a-z_][a-zA-Z0-9_]*\z/
      raise ArgumentError, "invalid fresh identifier prefix #{prefix.inspect}" unless prefix.match?(valid)
      reserved = constant ? @reserved_constants : @reserved_locals
      stem = constant ? "R2r#{prefix}" : "r2r_#{prefix}"
      number = 0
      loop do
        number += 1
        candidate = "#{stem}_#{number}".to_sym
        next if reserved.include?(candidate) || (!constant && env.key?(candidate))
        reserved << candidate
        return candidate.to_s
      end
    end

    def rewrite_statement(node, env)
      rewrite = @conversions.statement_rewrite(node)
      return nil unless rewrite
      reject(node, "recursive statement rewrite #{node.name}") if @rewrite_stack.include?(node.name)
      reject(node, "statement rewrite nesting limit exceeded") if @rewrite_stack.size >= 16

      emitter = StatementEmitter.new(self, env, node)
      @rewrite_stack << node.name
      begin
        outcome = rewrite.call(node, emitter)
        if outcome.nil? || outcome == false
          reject(node, "statement rewrite declined after emitting source") unless emitter.lines.empty?
          return nil
        end
        reject(node, "statement rewrite emitted no source") if emitter.lines.empty?
        source = emitter.lines.join("\n") + "\n"
        parsed = Prism.parse(source, scopes: [env.keys])
        if (error = parsed.errors.first)
          origin = emitter.origins.fetch(error.location.start_line - 1, location_for(node))
          raise Unsupported, "#{origin.first}:#{origin.last}: generated Ruby: #{error.message}"
        end
        reject(node, "statement rewrite emitted no statements") if parsed.value.statements.body.empty?
        locate_generated(parsed.value, emitter.origins)
        reserve_source_names(parsed.value)
        parsed.value.statements.body.map { |part| top_level_statement(part, env) }.join("\n")
      ensure
        @rewrite_stack.pop
      end
    end

    def locate_generated(node, origins)
      @source_origins[node] = origins.fetch(node.location.start_line - 1)
      node.compact_child_nodes.each { |child| locate_generated(child, origins) }
    end

    def block_parts(call, arity)
      block = call.block
      reject(call, "expected a block with #{arity} parameters") unless block.is_a?(Prism::BlockNode)
      params = block.parameters
      decl = params.parameters if params.is_a?(Prism::BlockParametersNode)
      unless decl && params.locals.empty? && decl.requireds.size == arity && decl.requireds == decl.compact_child_nodes &&
          decl.requireds.all? { |p| p.is_a?(Prism::RequiredParameterNode) }
        reject(block, "expected #{arity} simple block parameters")
      end
      reject(block, "expected a block body") unless block.body.is_a?(Prism::StatementsNode)
      [decl.requireds.map(&:name), block.body.body]
    end

    def rust_type(t)
      case t
      when :string then "String"
      when :int then "i64"
      when :u64 then "u64"
      when :bool then "bool"
      when :unit then "()"
      when Array
        case t.first
        when :vec then "Vec<#{rust_type(t.last)}>"
        when :option then "Option<#{rust_type(t.last)}>"
        when :native then t.last
        when :surface then raise Unsupported, "opaque surface type #{t.inspect} cannot be used in a helper signature"
        when :ref
          base = t.last
          return "&[#{rust_type(base.last)}]" if base.is_a?(Array) && base.first == :vec
          base == :string ? "&str" : "&#{rust_type(base)}"
        else raise Unsupported, "unsupported type #{t.inspect}"
        end
      else
        raise Unsupported, "unresolved type #{t.inspect}" unless @records.key?(t)
        "R_#{t}"
      end
    end

    def rust_string(s)
      '"' + s.each_char.map { |c|
        case c
        when '"', "\\" then "\\#{c}"
        when /[[:cntrl:]]/ then "\\u{#{c.ord.to_s(16)}}"
        else c
        end
      }.join + '"'
    end

    def owned(node, env)
      t, code = expr(node, env)
      reject(node, "unit native operation can only be used as a statement") if t == :unit
      reject(node, "scoped native receiver cannot escape its block") if surface_scoped?(t) ||
        (t.is_a?(Array) && t.first == :ref && surface_scoped?(t.last))
      if t.is_a?(Array) && t.first == :ref
        t = t.last
        code = if [:int, :u64, :bool].include?(t)
          "*(#{code})"
        elsif t == :string
          "(#{code}).to_string()"
        elsif t.is_a?(Array) && t.first == :vec
          "(#{code}).to_vec()"
        else
          "(*(#{code})).clone()"
        end
      elsif node.is_a?(Prism::LocalVariableReadNode) && ![:int, :u64, :bool].include?(t) &&
          !(t.is_a?(Array) && t.first == :surface)
        code = "(#{code}).clone()"
      end
      [t, code]
    end

    def borrowing(node, env)
      t, code = expr(node, env)
      return [t.last, code] if t.is_a?(Array) && t.first == :ref
      [t, "&(#{code})"]
    end

    def expr(node, env)
      case node
      when Prism::LocalVariableReadNode
        reject(node, "unbound local #{node.name}") unless env.key?(node.name)
        [env.fetch(node.name), var(node.name)]
      when Prism::InstanceVariableReadNode then app_reader_expr(node,env) || reject(node, "unknown instance variable")
      when Prism::TrueNode then [:bool, "true"]
      when Prism::FalseNode then [:bool, "false"]
      when Prism::StringNode then [:string, "#{rust_string(node.unescaped)}.to_owned()"]
      when Prism::ConstantReadNode then data_expr(node,env) || reject(node, "unknown constant #{node.name}")
      when Prism::IntegerNode
        reject(node, "integer outside i64") unless (-(2**63)...2**63).cover?(node.value)
        [:int, "#{node.value}_i64"]
      when Prism::InterpolatedStringNode
        pieces = node.parts.map do |part|
          if part.is_a?(Prism::StringNode)
            rust_string(part.unescaped)
          elsif part.is_a?(Prism::EmbeddedStatementsNode) && part.statements.body.one?
            t, code = owned(part.statements.body.first, env)
            reject(part, "expected a printable scalar") unless [:int,:u64,:bool,:string].include?(t)
            code
          else
            reject(part, "unsupported interpolation")
          end
        end
        [:string, "format!(\"#{'{}' * pieces.size}\", #{pieces.join(', ')})"]
      when Prism::ArrayNode
        return [[:vec,nil], "Vec::new()"] if node.elements.empty?
        elements = node.elements.map { |part| owned(part, env) }
        type = elements.first.first
        reject(node, "array element type mismatch") unless elements.all? { |element| element.first == type }
        [[:vec,type], "vec![#{elements.map(&:last).join(', ')}]"]
      when Prism::OrNode, Prism::AndNode
        l, left = owned(node.left, env)
        r, right = owned(node.right, env)
        reject(node, "expected boolean operands") unless l == :bool && r == :bool
        [:bool, "(#{left} #{node.is_a?(Prism::OrNode) ? '||' : '&&'} #{right})"]
      when Prism::ParenthesesNode
        body = node.body&.body
        reject(node, "expected one parenthesized expression") unless body&.one?
        type, value = expr(body.first, env)
        [type, "(#{value})"]
      when Prism::CallNode
        reject(node, "unsupported safe navigation") if node.safe_navigation?
        native_expr(node,env) || view_expr(node,env) || app_reader_expr(node,env) || record_expr(node,env) || data_expr(node,env) ||
          operator_expr(node,env) || helper_call(node,env) || conversion_expr(node,env) || reject(node, "unsupported call #{node.name}")
      when Prism::IfNode, Prism::UnlessNode then rule_expr(node,env)
      else reject(node, "unsupported expression #{node.type}")
      end
    end

    def record_expr(call, env)
      if call.name == :new && call.receiver.is_a?(Prism::ConstantReadNode) && (rec = @records[call.receiver.name])
        reject(call, "wrong record constructor arguments") if call.block || args(call).size != rec[:fields].size
        values = args(call).map { |arg| owned(arg, env) }
        types = values.map(&:first)
        rec[:types] ||= types
        reject(call, "inconsistent record field types") unless rec[:types] == types
        fields = rec[:fields].zip(values).map { |f, (_,v)| "f_#{f}: #{v}" }
        return [call.receiver.name, "R_#{call.receiver.name} { #{fields.join(', ')} }"]
      end
      return unless call.receiver && !call.block && args(call).empty? && @records.values.any? { |r| r[:fields].include?(call.name) }
      t, receiver = borrowing(call.receiver, env)
      rec = @records[t]
      index = rec && rec[:fields].index(call.name)
      return unless index
      field_type = rec[:types].fetch(index)
      field = "(#{receiver}).f_#{call.name}"
      [:int,:u64,:bool].include?(field_type) ? [field_type,field] : [[:ref,field_type],"&#{field}"]
    end

    def operator_expr(call, env)
      if call.receiver && call.name == :! && args(call).empty? && !call.block
        type, operand = owned(call.receiver, env)
        reject(call, "expected boolean operand") unless type == :bool
        return [:bool, "!(#{operand})"]
      end
      ops = %i[>= > < <= == != + - *]
      return unless call.receiver && ops.include?(call.name)
      reject(call, "expected one operand") unless args(call).one? && !call.block
      a, left = owned(call.receiver, env)
      b, right = owned(args(call).first, env)
      reject(call, "incompatible operands") unless a == b && [:int,:u64,:string,:bool].include?(a)
      if (checked = {:+ => :checked_add, :- => :checked_sub, :* => :checked_mul}[call.name])
        reject(call, "expected integer arithmetic") unless [:int, :u64].include?(a)
        [a, "(#{left}).#{checked}(#{right}).expect(\"integer outside #{a} range\")"]
      else
        [:bool, "(#{left} #{call.name} #{right})"]
      end
    end

    def conversion_expr(call, env)
      entries = @conversions.candidates(call.name, :expression)
      return nil if entries.empty? || !call.receiver
      reject(call, "conversion #{call.name} takes no arguments or block") unless args(call).empty? && !call.block
      type, receiver = borrowing(call.receiver, env)
      entry = conversion_entry(call, entries, type)
      return nil unless entry
      code = entry.lower.call(receiver)
      reject(call, "conversion #{call.name} must produce Rust code") unless code.is_a?(String) && !code.empty?
      [entry.result, mark(call, code)]
    end

    def conversion_statement(call, env)
      entries = @conversions.candidates(call.name, :iteration)
      return nil if entries.empty? || !call.receiver || !call.block
      reject(call, "unsupported safe navigation") if call.safe_navigation?
      reject(call, "conversion #{call.name} takes no arguments") unless args(call).empty?
      names, body = block_parts(call, 2)
      type, receiver = borrowing(call.receiver, env)
      entry = conversion_entry(call, entries, type)
      reject(call, "iteration #{call.name} requires an Array") if !entry && entries.any? { |candidate| candidate.receiver == :array }
      return nil unless entry
      reject(call, "iteration #{call.name} requires an Array") unless type.is_a?(Array) && type.first == :vec && type.last
      item, index = names.map { |name| var(name) }
      inner = env.merge(names[0] => [:ref, type.last], names[1] => :int)
      compiled_body = body.map { |part| statement(part, inner) }.join("\n")
      code = entry.lower.call(receiver, item, index, compiled_body)
      reject(call, "conversion #{call.name} must produce Rust code") unless code.is_a?(String) && !code.empty?
      code
    end

    def conversion_entry(call, entries, type)
      matches = entries.select { |entry| entry.receiver == type ||
        (entry.receiver == :array && type.is_a?(Array) && type.first == :vec) }
      reject(call, "ambiguous conversion #{call.name} for #{type.inspect}") if matches.length > 1
      matches.first
    end

    def statement(node, env)
      if node.is_a?(Prism::CallNode) && (expanded = rewrite_statement(node, env))
        return expanded
      end
      code = case node
      when Prism::LocalVariableWriteNode
        type, value = owned(node.value, env)
        reject(node, "incompatible local reassignment") if env.key?(node.name) && env[node.name] != type
        if type.is_a?(Array) && type.first == :vec && node.value.is_a?(Prism::LocalVariableReadNode)
          reject(node, "mutable array aliasing is unsupported")
        end
        declaration = env.key?(node.name) ? "" : "let mut "
        env[node.name] = type
        "#{declaration}#{var(node.name)} = #{value};"
      when Prism::NextNode
        reject(node, "expected next without a value") if node.arguments
        "continue;"
      when Prism::CallNode
        if node.receiver.nil? && %i[puts warn].include?(node.name)
          reject(node, "expected one output argument") unless args(node).one? && !node.block
          t, val = owned(args(node).first, env)
          reject(node, "expected a printable scalar") unless [:string,:int,:u64,:bool].include?(t)
          stream = node.name == :warn ? "eprint" : "print"
          "{ let text = (#{val}).to_string(); #{stream}!(\"{}\", text); if !text.ends_with('\\n') { #{stream}ln!(); } }"
        elsif node.name == :<< && node.receiver.is_a?(Prism::LocalVariableReadNode)
          t = env[node.receiver.name]
          reject(node, "expected an array append") unless t.is_a?(Array) && t.first == :vec && args(node).one? && !node.block
          item, val = owned(args(node).first, env)
          t[1] ||= item
          reject(node, "array element type mismatch") unless t[1] == item
          "#{var(node.receiver.name)}.push(#{val});"
        else
          data_statement(node,env) || conversion_statement(node,env) || "#{expr(node,env).last};"
        end
      else rule_statement(node,env) || reject(node, "unsupported statement #{node.type}")
      end
      mark(node,code)
    end

    def mark(node, code)
      @origins << location_for(node)
      "\u0001#{@origins.size}\u0002#{code}\u0001/\u0002"
    end

    def result(source)
      mapping = {}
      locations = {}
      stack = []
      lines = source.lines.map.with_index(1) do |line, index|
        current = stack.last
        line = line.gsub(/\u0001(\d+|\/)\u0002/) do
          if $1 == "/"
            stack.pop
          else
            current = @origins.fetch(Integer($1) - 1)
            stack << current
          end
          ""
        end
        if current
          locations[index] = current
          mapping[index] = current.last if current.first == @path
        end
        line
      end
      Program::Result.new(source: lines.join + "\n", mapping: mapping, notes: {}, ruby_lines: File.readlines(@path, encoding: "UTF-8"), locations: locations,
        dependencies: @dependencies.dup)
    end

    def reject(node, reason)
      path, line = location_for(node)
      raise Unsupported, "#{path}:#{line}: #{reason}"
    end
  end
end
