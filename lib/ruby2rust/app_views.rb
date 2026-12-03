module Ruby2Rust
  # Typed Phlex components used by the application compiler. The application
  # supplies expression lowering and its record/function type environment.
  module AppViews
    VIEW_FIELDS = :__app_view_fields

    # Called by the host's expression lowerer before ordinary call handling.
    def view_expr(node, env)
      return unless node.is_a?(Prism::CallNode) && node.name == :call &&
        !node.block && !node.safe_navigation? && args(node).empty?
      ctor = node.receiver
      return unless ctor.is_a?(Prism::CallNode) && ctor.name == :new &&
        !ctor.block && !ctor.safe_navigation? && ctor.receiver.is_a?(Prism::ConstantReadNode)
      klass = ctor.receiver.name
      return unless @components.key?(klass)
      values = args(ctor).map { |arg| expr(arg, env) }
      fn = app_compile_view(klass, values.map(&:first), ctor)
      call_args = args(ctor).zip(values).map { |arg, (type, rust)| app_borrow(type, rust) }
      [:string, "{ let mut html = String::new(); #{fn}(&mut html#{call_args.map { |v| ", #{v}" }.join}); html }"]
    end

    # Field names have explicit bindings in the render environment. The host
    # calls this for implicit readers and @field reads before normal calls.
    def app_reader_expr(node, env)
      fields = env[VIEW_FIELDS]
      return unless fields
      name = case node
      when Prism::InstanceVariableReadNode then node.name.to_s.delete_prefix('@').to_sym
      when Prism::CallNode
        node.name if !node.receiver && !node.block && args(node).empty?
      end
      return fields[name] if name && fields.key?(name)
    end

    private

    def app_compile_view(name, types, at)
      @views ||= {}
      @app_view_info ||= {}
      key = [name, types]
      return @app_view_info.fetch(key)[:fn] if @app_view_info.key?(key)
      members = app_members(@components.fetch(name))
      ctor_params = members[:initialize] ? app_params(members[:initialize]) : []
      reject(at, "wrong constructor argument count for #{name}") unless ctor_params.size == types.size
      fields = {}
      if members[:initialize]
        app_body(members[:initialize].body).each do |assignment|
          unless assignment.is_a?(Prism::InstanceVariableWriteNode) &&
              assignment.value.is_a?(Prism::LocalVariableReadNode) && ctor_params.include?(assignment.value.name)
            reject(assignment, 'expected a field assigned from a constructor parameter')
          end
          field = assignment.name.to_s.delete_prefix('@').to_sym
          reject(assignment, "duplicate field #{field}") if fields.key?(field)
          fields[field] = assignment.value.name
        end
      end
      reject(at, 'every reader needs an initialized field') unless members[:readers].sort == fields.keys.sort
      reject(at, 'every constructor parameter needs one field') unless fields.values.sort == ctor_params.sort
      fn = "render_#{name}_#{@app_view_info.size}"
      @app_view_info[key] = {fn: fn}
      env = {}
      bindings = {}
      field_args = ctor_params.map do |param|
        field = fields.key(param)
        type = types.fetch(ctor_params.index(param))
        identifier = "field_#{field}"
        bindings[field] = [app_borrowed_type(type), identifier]
        "#{identifier}: #{app_param_type(type)}"
      end
      env[VIEW_FIELDS] = bindings
      env[:__app_view_methods] = members[:methods]
      env[:__app_view_class] = name
      template = members[:methods][:view_template]
      reject(@components.fetch(name), 'expected def view_template') unless template
      reject(template, 'view_template expects no parameters') unless app_params(template).empty?
      statements = app_render_body(template.body, env)
      @views[key] = "fn #{fn}(out: &mut String#{field_args.map { |v| ", #{v}" }.join}) {\n#{app_indent(statements)}\n}"
      fn
    end

    def app_compile_helper(klass, name, method, types, caller_env)
      @views ||= {}
      @app_helper_info ||= {}
      fields = caller_env.fetch(VIEW_FIELDS)
      key = [klass, name, types, fields.map { |field, (type, _)| [field, type] }]
      return @app_helper_info.fetch(key) if @app_helper_info.key?(key)
      params = app_params(method)
      fn = "view_#{klass}_#{name}_#{@app_helper_info.size}"
      @app_helper_info[key] = fn
      env = params.zip(types).to_h
      env[VIEW_FIELDS] = fields
      env[:__app_view_methods] = caller_env[:__app_view_methods]
      env[:__app_view_class] = klass
      field_signature = fields.map { |field, (type, _)| "field_#{field}: #{app_param_type(type)}" }
      signature = params.zip(types).map { |param, type| "#{var(param)}: #{app_param_type(type)}" }
      statements = app_render_body(method.body, env)
      content_arg = app_yields?(method.body) ? ["content: &mut dyn FnMut(&mut String)"] : []
      @views[[:helper, key]] = "fn #{fn}(out: &mut String#{(field_signature + signature + content_arg).map { |arg| ", #{arg}" }.join}) {\n#{app_indent(statements)}\n}"
      fn
    end

    def app_render_body(node, env, tag_block: false)
      nodes = app_body(node)
      implicit = tag_block && app_implicit_text?(nodes.last, env)
      lines = []
      lines << 'let app_start = out.len();' if implicit && nodes.size > 1
      nodes.each_with_index do |statement, index|
        if implicit && index == nodes.size - 1
          text = app_plain(statement, env)
          lines << mark(statement, nodes.size > 1 ? "if out.len() == app_start { #{text} }" : text)
        else
          lines << app_render_statement(statement, env)
        end
      end
      lines.join("\n")
    end

    def app_render_statement(node, env)
      if node.is_a?(Prism::LocalVariableWriteNode)
        reject(node, 'local reassignment is unsupported') if env.key?(node.name)
        app_name(node.name, node)
        type, value = owned(node.value, env)
        env[node.name] = type
        return mark(node, "let #{var(node.name)} = #{value};")
      end
      if node.is_a?(Prism::YieldNode)
        reject(node, 'expected yield without arguments') if node.arguments
        return mark(node, 'content(out);')
      end
      reject(node, 'unsupported view statement') unless node.is_a?(Prism::CallNode) && !node.safe_navigation?
      code =
      if node.name == :each && node.block
        receiver_type, receiver = expr(node.receiver, env)
        item_type = case receiver_type
        when Array
          receiver_type[0] == :vec ? receiver_type[1] : (receiver_type[0] == :ref && receiver_type[1].is_a?(Array) && receiver_type[1][0] == :vec ? receiver_type[1][1] : nil)
        end
        reject(node, 'expected each on a typed collection') unless item_type && args(node).empty?
        names, = block_parts(node, 1)
        name = names.first
        child = env.merge(name => [:ref, item_type])
        "for #{var(name)} in #{receiver}.iter() {\n#{app_indent(app_render_body(node.block.body, child))}\n}"
      elsif !node.receiver && PhlexProgram::TAGS.include?(node.name)
        reject(node, 'expected a rendering block') unless node.block.is_a?(Prism::BlockNode) && !node.block.parameters
        "#{app_open_tag(node, env)}\n#{app_render_body(node.block.body, env.dup, tag_block: true)}\nout.push_str(#{app_quote("</#{node.name}>")});"
      elsif !node.receiver && node.name == :plain
        reject(node, 'plain expects one value and no block') unless args(node).size == 1 && !node.block
        app_plain(args(node).first, env)
      elsif !node.receiver && node.name == :render
        reject(node, 'render expects one component and no block') unless args(node).size == 1 && !node.block
        ctor = args(node).first
        unless ctor.is_a?(Prism::CallNode) && ctor.name == :new && ctor.receiver.is_a?(Prism::ConstantReadNode) &&
            !ctor.block && @components.key?(ctor.receiver.name)
          reject(ctor, 'expected a component constructor')
        end
        values = args(ctor).map { |arg| expr(arg, env) }
        fn = app_compile_view(ctor.receiver.name, values.map(&:first), ctor)
        "#{fn}(out#{values.map { |type, rust| ", #{app_borrow(type, rust)}" }.join});"
      elsif !node.receiver && (method = (env[:__app_view_methods] || {})[node.name])
        has_content = app_yields?(method.body)
        reject(node, "wrong arguments or block for #{node.name}") unless
          !!node.block == has_content && args(node).size == app_params(method).size &&
          (!node.block || (node.block.is_a?(Prism::BlockNode) && !node.block.parameters))
        values = args(node).map { |arg| expr(arg, env) }
        fn = app_compile_helper(env[:__app_view_class], node.name, method, values.map(&:first), env)
        field_args = env.fetch(VIEW_FIELDS).map { |_, (_, rust)| ", #{rust}" }.join
        call = "#{fn}(out#{field_args}#{values.map { |type, rust| ", #{app_borrow(type, rust)}" }.join}"
        if node.block
          "#{call}, &mut |out| {\n#{app_indent(app_render_body(node.block.body, env.dup))}\n});"
        else
          "#{call});"
        end
      else
        reject(node, "unsupported view call #{node.name}")
      end
      mark(node, code)
    end

    def app_members(klass)
      methods = {}
      readers = []
      initializer = nil
      app_body(klass.body).each do |member|
        if member.is_a?(Prism::CallNode) && member.name == :attr_reader && !member.receiver && !member.block
          args(member).each do |arg|
            reject(arg, 'expected literal reader name') unless arg.is_a?(Prism::SymbolNode)
            name = app_name(arg.unescaped.to_sym, arg)
            reject(arg, "duplicate reader #{name}") if readers.include?(name)
            readers << name
          end
        elsif member.is_a?(Prism::DefNode) && !member.receiver
          app_name(member.name, member)
          reject(member, "duplicate method #{member.name}") if methods.key?(member.name) || (member.name == :initialize && initializer)
          member.name == :initialize ? initializer = member : methods[member.name] = member
        else
          reject(member, 'expected an instance method or attr_reader')
        end
      end
      readers.each { |name| reject(klass, "reader conflicts with method #{name}") if methods.key?(name) }
      {methods: methods, readers: readers, initialize: initializer}
    end

    def app_params(method)
      params = method.parameters
      return [] unless params
      requireds = params.requireds
      reject(params, 'expected required positional parameters') unless
        requireds.all? { |param| param.is_a?(Prism::RequiredParameterNode) } &&
        params.compact_child_nodes.size == requireds.size
      names = requireds.map { |param| app_name(param.name, param) }
      reject(params, 'duplicate method parameter') if names.uniq.size != names.size
      names
    end

    def app_body(node)
      return [] unless node
      reject(node, 'expected a statement list') unless node.is_a?(Prism::StatementsNode)
      node.body
    end

    def app_borrowed_type(type)
      return type if type == :int || type == :bool || type == :string
      type.is_a?(Array) && type[0] == :ref ? type : [:ref, type]
    end

    def app_param_type(type)
      return '&i64' if type == [:ref, :int]
      return '&bool' if type == [:ref, :bool]
      base = type.is_a?(Array) && type[0] == :ref ? type[1] : type
      case base
      when :string then '&str'
      when :int then 'i64'
      when :bool then 'bool'
      when Array
        reject(@components.values.first, "unsupported view type #{type.inspect}") unless base[0] == :vec
        "&[#{rust_type(base[1])}]"
      else "&#{rust_type(base)}"
      end
    end

    def app_borrow(type, rust)
      return rust if type == :int || type == :bool || (type.is_a?(Array) && type[0] == :ref)
      "&#{rust}"
    end

    def app_quote(value)
      '"' + value.each_char.map { |char| char == '"' || char == '\\' ? "\\#{char}" : char }.join + '"'
    end

    def app_name(name, node)
      reject(node, 'expected a simple name') unless name.to_s.match?(/\A[a-z_][a-z0-9_]*\z/) &&
        !%w[self super crate].include?(name.to_s)
      name
    end

    def app_yields?(node)
      node && (node.is_a?(Prism::YieldNode) || node.compact_child_nodes.any? { |child| app_yields?(child) })
    end

    def app_implicit_text?(node, env)
      return false unless node
      node.is_a?(Prism::StringNode) || node.is_a?(Prism::LocalVariableReadNode) ||
        node.is_a?(Prism::InstanceVariableReadNode) ||
        (node.is_a?(Prism::CallNode) && !node.receiver && !node.block && args(node).empty? &&
         env.fetch(VIEW_FIELDS, {}).key?(node.name))
    end

    def app_plain(node, env)
      type, rust = expr(node, env)
      case type
      when :string then "plain(out, &#{rust});"
      when :int then "plain(out, &(#{rust}).to_string());"
      when [:ref, :string] then "plain(out, #{rust});"
      when [:ref, :int] then "plain(out, &(*#{rust}).to_string());"
      else reject(node, "plain cannot render #{type.inspect}")
      end
    end

    def app_open_tag(call, env)
      values = args(call)
      reject(call, 'expected keyword attributes') unless values.empty? ||
        (values.one? && values.first.is_a?(Prism::KeywordHashNode))
      source = ["out.push_str(#{app_quote("<#{call.name}")});"]
      seen = []
      (values.first&.elements || []).each do |pair|
        reject(pair, 'expected literal attribute name') unless pair.is_a?(Prism::AssocNode) && pair.key.is_a?(Prism::SymbolNode)
        key = pair.key.unescaped.to_sym
        reject(pair, "unsupported or duplicate attribute #{key}") unless PhlexProgram::ATTRIBUTES.include?(key) && !seen.include?(key)
        seen << key
        source << "out.push_str(#{app_quote(" #{key}=\"")});"
        type, value = expr(pair.value, env)
        reject(pair.value, 'expected string attribute') unless type == :string || type == [:ref, :string]
        source << %Q{out.push_str(&(#{value}).replace('"', "&quot;"));}
        source << 'out.push_str("\"");'
      end
      source << 'out.push_str(">");'
      source.join("\n")
    end
  end
end
