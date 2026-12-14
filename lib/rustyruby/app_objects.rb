module RustyRuby
  module AppObjects
    def declare_object(node, mixin: false)
      name = node.constant_path
      reject(node, "expected a simple class name") unless name.is_a?(Prism::ConstantReadNode)
      reject(node, "duplicate class #{name.name}") if @mixins.key?(name.name) || @objects.key?(name.name) || @records.key?(name.name) || @components.key?(name.name)
      methods = {}
      readers = []
      inherited = {}
      (node.body&.body || []).each do |member|
        if member.is_a?(Prism::CallNode) && !member.receiver && member.name == :include && !member.block
          reject(member, "include expects a module") if args(member).empty?
          args(member).reverse_each do |arg|
            mod = @mixins[arg.name] if arg.is_a?(Prism::ConstantReadNode)
            reject(arg, "expected a previously defined module") unless mod
            inherited.merge!(mod[:methods])
            readers.concat(mod[:readers])
          end
          next
        end
        if member.is_a?(Prism::CallNode) && !member.receiver && member.name == :attr_reader && !member.block
          args(member).each do |arg|
            reject(arg, "expected simple reader name") unless arg.is_a?(Prism::SymbolNode) && arg.unescaped.match?(/\A[a-z_]\w*\z/)
            readers << arg.unescaped.to_sym
          end
          next
        end
        reject(member, "expected an ordinary instance method") unless member.is_a?(Prism::DefNode) && !member.receiver
        reject(member, "duplicate instance method #{member.name}") if methods.key?(member.name)
        methods[member.name] = member
      end
      registry = mixin ? @mixins : @objects
      registry[name.name] = {methods: inherited.merge(methods), readers: readers}
    end

    def object_expr(call, env)
      receiver = call.receiver
      if receiver.is_a?(Prism::ConstantReadNode) && call.name == :new && (klass = @objects[receiver.name])
        reject(call, "constructor block unsupported") if call.block
        ctor = klass[:methods][:initialize]
        params = ctor ? helper_parameters(ctor) : []
        if params.all? { |param| param.is_a?(Prism::RequiredParameterNode) } && args(call).none? { |arg| arg.is_a?(Prism::KeywordHashNode) }
          reject(call, "wrong constructor argument count") unless params.size == args(call).size
          arguments = args(call).map { |arg| owned(arg, env) }
          argument_bindings = []
        else
          arguments, argument_bindings = bound_helper_arguments(call, params, env, constructor: true)
        end
        inner = params.map(&:name).zip(arguments.map(&:first)).to_h
        fields = {}
        assignments = (ctor&.body&.body || []).map do |stmt|
          reject(stmt, "expected an instance field assignment in initialize") unless stmt.is_a?(Prism::InstanceVariableWriteNode)
          key = stmt.name.to_s.delete_prefix("@")
          reject(stmt, "duplicate initializer field") if fields.key?(key)
          type, value = owned(stmt.value, inner)
          # An empty Hash.new(default) may first acquire its key type at a
          # later constructor call. Keep all uses of that field consistent.
          previous = klass[:fields]&.fetch(key, nil)
          if previous.is_a?(Array) && previous.first == :hash && type.is_a?(Array) && type.first == :hash
            previous[1] ||= type[1]
            type[1] ||= previous[1]
          end
          reject(stmt, "Results and native errors cannot be stored in class fields yet") if affine_type?(type)
          fields[key] = type
          "f_#{key}: #{value}"
        end
        reject(call, "inconsistent constructor field types") if klass[:fields] && klass[:fields] != fields
        klass[:fields] = fields
        # Evaluate caller arguments before introducing constructor-local names.
        pattern = params.map { |p| var(p.name) }.join(", ")
        bindings = params.empty? ? "" : "let (#{pattern},) = (#{arguments.map { |argument| argument[1] }.join(', ')},);"
        construction = "{ #{bindings} O_#{receiver.name} { #{assignments.join(', ')} } }"
        return [[:object, receiver.name], with_argument_bindings(argument_bindings, construction)]
      end
      return unless @objects.values.any? { |klass| klass[:methods].key?(call.name) || klass[:readers].include?(call.name) }
      return if call.block || receiver.is_a?(Prism::ConstantReadNode)
      if receiver && !receiver.is_a?(Prism::SelfNode)
        type, instance = borrowing(receiver, env)
      elsif (type = env[OBJECT_TYPE])
        instance = "this"
      else
        return
      end
      return unless type.is_a?(Array) && type.first == :object
      klass = @objects.fetch(type.last)
      method = klass[:methods][call.name]
      if !method && klass[:readers].include?(call.name)
        field = klass.fetch(:fields)[call.name.to_s]
        reject(call, "reader needs initialized field and no arguments") unless field && args(call).empty?
        return [[:ref, field], "&(#{instance}).f_#{call.name}"]
      end
      return unless method
      reject(call, "unknown method #{call.name} on #{type.last}") unless method && call.name != :initialize
      parameters = helper_parameters(method)
      values, argument_bindings = bound_helper_arguments(call, parameters, env)
      key = [type.last, call.name]
      reject(call, "recursive method #{call.name}") if @helper_compiling&.include?(key)
      signature = values.map(&:first)
      @helper_signatures ||= {}
      @helper_compiling ||= []
      function = "obj_#{type.last}_#{app_helper_name(method)}"
      if @helper_signatures.key?(key)
        helper_argument_mismatch(call, parameters, @helper_signatures[key], values) unless @helper_signatures[key] == signature
      else
        @helper_signatures[key] = signature
        fields = klass.fetch(:fields).to_h { |name, t| [name.to_sym, [[:ref, t], "&this.f_#{name}"]] }
        compile_app_helper(method, parameters, signature, key: key, function: function,
          extra_env: {OBJECT_FIELDS => fields, OBJECT_TYPE => type}, receiver: "this: &O_#{type.last}")
      end
      receiver_name = instance
      unless argument_bindings.empty?
        receiver_name = fresh_owned_name("r2r_receiver")
        argument_bindings.unshift([receiver_name, instance])
      end
      invocation = "#{function}(#{([receiver_name] + values.map { |value| value[1] }).join(', ')})"
      [@helper_returns.fetch(key), with_argument_bindings(argument_bindings, invocation)]
    end

    OBJECT_TYPE = Object.new.freeze
    OBJECT_FIELDS = Object.new.freeze
  end
end
