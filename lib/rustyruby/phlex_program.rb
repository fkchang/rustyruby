module RustyRuby
  # Compile a statically resolved HTML component. Methods render into the
  # caller's buffer; yielding passes that same buffer into a Rust closure.
  class PhlexProgram
    TAGS = %i[article section div span h1 h2 h3 p strong em ul li].freeze
    ATTRIBUTES = %i[class id title].freeze
    RESERVED = (TAGS + %i[plain call initialize attr_reader method_missing before_template after_template around_template before_render after_render around_render]).freeze
    Method = Struct.new(:node, :parameters, :yields)
    HTML_TEXT = <<~'RUST'
      fn plain(out: &mut String, text: &str) {
          for c in text.chars() {
              match c {
                  '&' => out.push_str("&amp;"),
                  '<' => out.push_str("&lt;"),
                  '>' => out.push_str("&gt;"),
                  '"' => out.push_str("&quot;"),
                  '\'' => out.push_str("&#39;"),
                  _ => out.push(c),
              }
          }
      }
    RUST

    def initialize(path, ruby_lines)
      @path = path
      @ruby_lines = ruby_lines
      @lines = []
      @map = {}
      @notes = {}
      @indent = 0
      @methods = {}
      @readers = {}
    end

    def compile(statements)
      dependency, klass, output = statements
      unless named_call?(dependency, :require) && arguments(dependency).size == 1 &&
          arguments(dependency).first.is_a?(Prism::StringNode) && arguments(dependency).first.unescaped == "phlex"
        reject(dependency, 'expected require "phlex"')
      end
      unless klass.is_a?(Prism::ClassNode) && klass.constant_path.is_a?(Prism::ConstantReadNode) &&
          klass.superclass.is_a?(Prism::ConstantPathNode) && klass.superclass.name == :HTML &&
          klass.superclass.parent.is_a?(Prism::ConstantReadNode) && klass.superclass.parent.name == :Phlex
        reject(klass || dependency, "expected a class inheriting Phlex::HTML")
      end
      reject(statements[3], "expected one component and one render call") if statements.size > 3
      @class_name = klass.constant_path.name
      body(klass.body).each { |member| register(member) }
      reject(klass, "expected def view_template") unless @methods.key?(:view_template)
      locals = initializer(klass)
      emit("#![forbid(unsafe_code)]")
      emit(HTML_TEXT.rstrip)
      if @readers.empty?
        emit("struct Component;", klass)
        emit("impl Component {")
      else
        fields = @readers.keys.map { |name| "field_#{name}: &'a str" }
        emit("struct Component<'a> { #{fields.join(', ')} }", klass)
        emit("impl Component<'_> {")
      end
      @methods.each_value { |method| render_method(method) }
      emit("}")
      render_main(output || klass, locals)
      Program::Result.new(source: @lines.join("\n") + "\n", mapping: @map, notes: @notes, ruby_lines: @ruby_lines)
    end

    # Emit a reusable renderer for a Loco controller. The constructor's post
    # field is supplied as its already extracted title string.
    def compile_loco_component(klass, function_name)
      @loco_component = true
      @class_name = klass.constant_path.name
      body(klass.body).each { |member| register(member) }
      reject(klass, "expected def view_template") unless @methods.key?(:view_template)
      reject(klass, "expected initialize(post)") unless @initializer&.parameters == [:post]
      @readers[:post] ||= klass
      fields = initializer(klass)
      reject(klass, "expected @post = post") unless fields == { post: :post }
      emit(HTML_TEXT.rstrip)
      emit("struct Component<'a> { post_title: &'a str }", klass)
      emit("impl Component<'_> {")
      @methods.each_value { |method| render_method(method) }
      emit("}")
      emit("pub fn #{function_name}(title: &str) -> String {", klass)
      nested do
        emit("let page = Component { post_title: title };")
        emit("let mut out = String::new();")
        emit("page.render_view_template(&mut out);")
        emit("out")
      end
      emit("}")
      Program::Result.new(source: @lines.join("\n") + "\n", mapping: @map, notes: @notes, ruby_lines: @ruby_lines)
    end

    private

    def emit(text, origin = nil)
      text.each_line do |line|
        @lines << ("    " * @indent + line.chomp)
        @map[@lines.size] = origin.location.start_line if origin
      end
    end

    def nested
      @indent += 1
      yield
      @indent -= 1
    end

    def arguments(call)
      call.arguments&.arguments || []
    end

    def named_call?(node, name)
      node.is_a?(Prism::CallNode) && !node.receiver && !node.block && node.name == name
    end

    def name!(name, node)
      reject(node, "expected a simple name") unless name.to_s.match?(/\A[a-z_][a-z0-9_]*\z/)
      name
    end

    def yields?(node)
      node && (node.is_a?(Prism::YieldNode) || node.compact_child_nodes.any? { |child| yields?(child) })
    end

    def register(node)
      if named_call?(node, :attr_reader)
        reject(node, "expected reader names") if arguments(node).empty?
        arguments(node).each do |arg|
          reject(arg, "expected literal reader name") unless arg.is_a?(Prism::SymbolNode)
          name = name!(arg.unescaped.to_sym, arg)
          check_name(name, arg)
          @readers[name] = arg
        end
        return
      end
      reject(node, "expected an instance method or attr_reader") unless node.is_a?(Prism::DefNode) && !node.receiver
      name = name!(node.name, node)
      params = node.parameters
      if params && (params.compact_child_nodes != params.requireds || !params.requireds.all? { |p| p.is_a?(Prism::RequiredParameterNode) })
        reject(params, "expected required positional parameters")
      end
      names = (params&.requireds || []).map { |p| name!(p.name, p) }
      reject(node, "duplicate method parameter") if names.uniq.size != names.size
      if name == :initialize
        reject(node, "duplicate initialize") if @initializer
        @initializer = Method.new(node, names, false)
      else
        check_name(name, node)
        if name == :view_template && (!names.empty? || yields?(node.body))
          reject(node, "entry template expects no parameters or content block")
        end
        @methods[name] = Method.new(node, names, yields?(node.body))
      end
    end

    def check_name(name, node)
      if @methods.key?(name) || @readers.key?(name) || RESERVED.include?(name)
        reject(node, "duplicate or reserved component name #{name}")
      end
    end

    def body(node)
      return [] unless node
      reject(node, "expected a statement list") unless node.is_a?(Prism::StatementsNode)
      node.body
    end

    # One-to-one field initialization from constructor arguments.
    def initializer(klass)
      fields = {}
      if @initializer
        body(@initializer.node.body).each do |node|
          unless node.is_a?(Prism::InstanceVariableWriteNode) && node.value.is_a?(Prism::LocalVariableReadNode) &&
              @initializer.parameters.include?(node.value.name)
            reject(node, "expected a reader field initialized from a constructor argument")
          end
          field = node.name.to_s.delete_prefix("@").to_sym
          reject(node, "undeclared or repeated field #{field}") unless @readers.key?(field) && !fields.key?(field)
          fields[field] = node.value.name
        end
      end
      reject(klass, "every reader needs an initialized field") unless fields.keys.sort == @readers.keys.sort
      fields
    end

    def render_method(method)
      node = method.node
      params = ["&self", "out: &mut String"] + method.parameters.map { |name| "v_#{name}: &str" }
      params << "content: &mut dyn FnMut(&mut String)" if method.yields
      @current_method = method
      nested do
        emit("fn render_#{node.name}(#{params.join(', ')}) {", node)
        nested { render_body(node.body, method.parameters.dup) }
        emit("}")
      end
    end

    def render_body(statements, locals, tag_block: false)
      nodes = body(statements)
      implicit = tag_block && text_node?(nodes.last)
      check_writes = implicit && nodes.size > 1
      emit("let start = out.len();", nodes.last) if check_writes
      nodes.each_with_index do |node, index|
        if implicit && index == nodes.size - 1
          append = "plain(out, #{text(node, locals)});"
          emit(check_writes ? "if out.len() == start { #{append} }" : append, node)
        elsif node.is_a?(Prism::LocalVariableWriteNode)
          reject(node, "local reassignment or capture mutation is unsupported") if locals.include?(node.name) || node.depth != 0
          reject(node, "use plain to render this final assignment") if index == nodes.size - 1
          emit("let v_#{name!(node.name, node)} = #{text(node.value, locals)};", node)
          locals << node.name
        elsif node.is_a?(Prism::YieldNode)
          reject(node, "expected yield without arguments") if node.arguments || !@current_method.yields
          emit("content(out);", node)
          @notes[node.location.start_line] = "Yield lends the same mutable output buffer to the caller's block."
        elsif node.is_a?(Prism::CallNode) && !node.receiver
          render_call(node, locals)
        else
          reject(node, "unsupported rendering expression; use plain for explicit text")
        end
      end
    end

    def text_node?(node)
      node.is_a?(Prism::StringNode) || node.is_a?(Prism::LocalVariableReadNode) ||
        node.is_a?(Prism::InstanceVariableReadNode) || (node.is_a?(Prism::CallNode) &&
          (@readers.key?(node.name) || (@loco_component && node.name == :title &&
            node.receiver.is_a?(Prism::InstanceVariableReadNode) && node.receiver.name == :@post)))
    end

    def text(node, locals)
      case node
      when Prism::StringNode then rust_string(node)
      when Prism::LocalVariableReadNode
        return "v_#{node.name}" if locals.include?(node.name)
      when Prism::InstanceVariableReadNode
        field = node.name.to_s.delete_prefix("@").to_sym
        reject(node, "use @post.title for post text") if @loco_component && field == :post
        return "self.field_#{field}" if @readers.key?(field)
      when Prism::CallNode
        reject(node, "use @post.title for post text") if @loco_component && node.name == :post && !node.receiver
        return "self.field_#{node.name}" if @readers.key?(node.name) && named_call?(node, node.name) && arguments(node).empty?
        if @loco_component && node.name == :title && !node.block && arguments(node).empty? &&
            node.receiver.is_a?(Prism::InstanceVariableReadNode) && node.receiver.name == :@post
          return "self.post_title"
        end
      end || reject(node, "expected a string literal, local or declared reader")
    end

    def render_call(call, locals)
      args = arguments(call)
      block = call.block
      if block && (!block.is_a?(Prism::BlockNode) || block.parameters)
        reject(block, "expected a parameterless rendering block")
      end
      if TAGS.include?(call.name)
        open_tag(call, args, locals)
        if block
          emit("{")
          nested { render_body(block.body, locals.dup, tag_block: true) }
          emit("}")
        end
        emit("out.push_str(\"</#{call.name}>\");", call)
      elsif call.name == :plain && args.size == 1 && !block
        emit("plain(out, #{text(args.first, locals)});", call)
      elsif (method = @methods[call.name])
        reject(call, "wrong arguments or block for #{call.name}") unless args.size == method.parameters.size && !!block == !!method.yields
        values = ["out"] + args.map { |arg| text(arg, locals) }
        prefix = "self.render_#{call.name}(#{values.join(', ')}"
        if block
          emit(prefix + ", &mut |out| {", call)
          nested { render_body(block.body, locals.dup) }
          emit("});")
        else
          emit(prefix + ");", call)
        end
      else
        reject(call, "unknown or unsupported rendering method #{call.name}")
      end
    end

    def open_tag(call, args, locals)
      prefix = "<#{call.name}"
      unless args.empty? || (args.one? && args.first.is_a?(Prism::KeywordHashNode))
        reject(call, "expected string keyword attributes")
      end
      seen = []
      (args.first&.elements || []).each do |pair|
        unless pair.is_a?(Prism::AssocNode) && pair.key.is_a?(Prism::SymbolNode)
          reject(pair, "expected literal attribute name")
        end
        key = pair.key.unescaped.to_sym
        reject(pair, "unsupported or duplicate attribute #{key}") unless ATTRIBUTES.include?(key) && !seen.include?(key)
        seen << key
        prefix << " #{key}=\""
        if pair.value.is_a?(Prism::StringNode)
          prefix << string_value(pair.value).gsub('"', "&quot;")
        else
          emit("out.push_str(#{quote(prefix)});", pair)
          emit(%Q{out.push_str(&#{text(pair.value, locals)}.replace('"', "&quot;"));}, pair)
          prefix = +""
        end
        prefix << '"'
      end
      emit("out.push_str(#{quote(prefix + '>')});", call)
    end

    def render_main(output, fields)
      unless (named_call?(output, :puts) || named_call?(output, :print)) && arguments(output).size == 1
        reject(output, "expected puts or print Component.new(...).call")
      end
      render = arguments(output).first
      ctor = render.receiver if render.is_a?(Prism::CallNode) && render.name == :call && !render.block && arguments(render).empty? && !render.safe_navigation?
      unless ctor.is_a?(Prism::CallNode) && ctor.name == :new && !ctor.block && !ctor.safe_navigation? &&
          ctor.receiver.is_a?(Prism::ConstantReadNode) && ctor.receiver.name == @class_name
        reject(render, "expected #{@class_name}.new(...).call")
      end
      params = @initializer&.parameters || []
      reject(ctor, "wrong constructor argument count") unless params.size == arguments(ctor).size
      emit("fn main() {", output)
      nested do
        arguments(ctor).zip(params).each do |arg, name|
          if arg.is_a?(Prism::StringNode)
            emit("let v_#{name} = #{rust_string(arg)};", arg)
          else
            unless arg.is_a?(Prism::CallNode) && arg.receiver.is_a?(Prism::ConstantReadNode) && arg.receiver.name == :ARGV &&
                arg.name == :fetch && !arg.block && arguments(arg).size == 2 && arguments(arg)[0].is_a?(Prism::IntegerNode) &&
                (0..2**31-1).cover?(arguments(arg)[0].value) && arguments(arg)[1].is_a?(Prism::StringNode)
              reject(arg, "expected a string or ARGV.fetch(index, literal default)")
            end
            index, fallback = arguments(arg)
            emit("let owned_#{name} = std::env::args().skip(1).nth(#{index.value});", arg)
            emit("let v_#{name} = owned_#{name}.as_deref().unwrap_or(#{rust_string(fallback)});", arg)
          end
        end
        emit("let page = Component { #{fields.map { |field, param| "field_#{field}: v_#{param}" }.join(', ')} };", ctor)
        emit("let mut out = String::new();")
        emit("page.render_view_template(&mut out);", render)
        emit('print!("{}", out);', output)
        emit(%q{if !out.ends_with('\n') { println!(); }}, output) if output.name == :puts
      end
      emit("}")
    end

    def rust_string(node)
      quote(string_value(node))
    end

    def string_value(node)
      value = node.unescaped.encode("UTF-8")
      reject(node, "expected UTF-8 text") unless value.valid_encoding?
      value
    rescue EncodingError
      reject(node, "expected UTF-8 text")
    end

    def quote(value)
      '"' + value.each_char.map { |c|
        case c
        when '"', "\\" then "\\#{c}"
        when /[[:cntrl:]]/ then "\\u{#{c.ord.to_s(16)}}"
        else c
        end
      }.join + '"'
    end

    def reject(node, reason)
      raise Unsupported.new(reason, path: @path, line: node.location.start_line)
    end
  end
end
