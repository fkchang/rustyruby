require_relative "app_object_fields"

module RustyRuby
  module AppObjects
    include AppObjectFields

    def declare_object(node, mixin: false)
      name = node.constant_path
      reject(node, "expected a simple class name") unless name.is_a?(Prism::ConstantReadNode)
      reject(node, "duplicate class #{name.name}") if @mixins.key?(name.name) || @objects.key?(name.name) || @records.key?(name.name) || @components.key?(name.name)
      methods = {}
      readers = []
      writers = []
      inherited = {}
      (node.body&.body || []).each do |member|
        if member.is_a?(Prism::CallNode) && !member.receiver && member.name == :include && !member.block
          reject(member, "include expects a module") if args(member).empty?
          args(member).reverse_each do |arg|
            mod = @mixins[arg.name] if arg.is_a?(Prism::ConstantReadNode)
            reject(arg, "expected a previously defined module") unless mod
            inherited.merge!(mod[:methods])
            readers.concat(mod[:readers])
            writers.concat(mod[:writers])
          end
          next
        end
        if member.is_a?(Prism::CallNode) && !member.receiver && %i[attr_reader attr_writer attr_accessor].include?(member.name) && !member.block
          args(member).each do |arg|
            reject(arg, "expected simple attribute name") unless arg.is_a?(Prism::SymbolNode) && arg.unescaped.match?(/\A[a-z_]\w*\z/)
            readers << arg.unescaped unless member.name == :attr_writer
            writers << arg.unescaped unless member.name == :attr_reader
          end
          next
        end
        reject(member, "expected an ordinary instance method") unless member.is_a?(Prism::DefNode) && !member.receiver
        reject(member, "duplicate instance method #{member.name}") if methods.key?(member.name)
        methods[member.name] = member
      end
      registry = mixin ? @mixins : @objects
      methods = inherited.merge(methods)
      writes = methods.except(:initialize).values.flat_map { |method| instance_fields_written(method.body) }
      registry[name.name] = {methods: methods, readers: readers.uniq, writers: writers.uniq, writes: (writers + writes).uniq}
    end

    def object_expr(call, env)
      receiver = call.receiver
      if receiver.is_a?(Prism::ConstantReadNode) && call.name == :new && (klass = @objects[receiver.name])
        return construct_object(call, env, receiver.name, klass)
      end
      name = call.name.to_s
      field = name.delete_suffix("=")
      setter = field != name
      return unless @objects.values.any? do |klass|
        klass[:methods].key?(call.name) || (setter ? klass[:writers].include?(field) || klass[:readers].include?(field) : klass[:readers].include?(field))
      end
      return if receiver.is_a?(Prism::ConstantReadNode)
      type, instance = receiver ? borrowing(receiver, env) : [env[OBJECT_TYPE], "this"]
      return unless object_type?(type)
      klass = @objects.fetch(type.last)
      method = klass[:methods][call.name]
      if method
        return object_method(call, env, type, instance, method)
      end
      return if call.block
      if setter && klass[:writers].include?(field)
        reject(call, "writer #{name} expects one argument") unless args(call).one?
        return object_field_assignment(args(call).first, klass, field, instance, owned(args(call).first, env))
      end
      if setter && klass[:readers].include?(field)
        reject(call, "attribute #{field} is read-only")
      end
      return unless klass[:readers].include?(name)
      reject(call, "reader needs initialized field and no arguments") unless klass[:fields].key?(name) && args(call).empty?
      object_field_read(call, klass, name, instance)
    end

    def construct_object(call, env, name, klass)
      reject(call, "constructor block unsupported") if call.block
      ctor = klass[:methods][:initialize]
      reject(ctor.parameters.block, "constructor &block unsupported") if ctor&.parameters&.block
      params = ctor ? helper_parameters(ctor) : []
      if params.all? { |param| param.is_a?(Prism::RequiredParameterNode) } && args(call).none? { |arg| arg.is_a?(Prism::KeywordHashNode) }
        reject(call, "wrong constructor argument count") unless params.size == args(call).size
        arguments = args(call).map { |arg| owned(arg, env) }
        argument_bindings = []
      else
        arguments, argument_bindings = bound_helper_arguments(call, params, env, constructor: true)
      end
      inner = params.map(&:name).zip(arguments.map(&:first)).to_h
      assignments = object_initializers(ctor, inner, klass, call)
      # Evaluate caller arguments before introducing constructor-local names.
      pattern = params.map { |p| var(p.name) }.join(", ")
      bindings = params.empty? ? "" : "let (#{pattern},) = (#{arguments.map { |argument| argument[1] }.join(', ')},);"
      instance = "O_#{name} { #{assignments.join(', ')} }"
      instance = "std::rc::Rc::new(#{instance})" if mutable_object?(name)
      [[:object, name], with_argument_bindings(argument_bindings, "{ #{bindings} #{instance} }")]
    end

    def object_method(call, env, type, instance, method)
      reject(call, "unknown method #{call.name} on #{type.last}") if call.name == :initialize
      if call.block
        return block_helper_call(call, env, method, key: [type.last, call.name], function: "obj_#{type.last}_#{app_helper_name(method)}",
          receiver: instance, extra_env: {OBJECT_TYPE => type})
      end
      instance_method_call(call, env, owner: type.last, method: method, instance: instance,
        receiver: "this: &#{rust_type(type)}", extra_env: {OBJECT_TYPE => type})
    end

    # Compiles an instance method of a class or record once per signature and calls it.
    # A record's initialize has no instance yet.
    def instance_method_call(call, env, owner:, method:, instance:, receiver:, extra_env:)
      parameters = helper_parameters(method)
      assignment = call.attribute_write?
      prefix = ""
      if assignment
        reject(call, "setter #{call.name} must take one positional argument") unless args(call).one? && parameters.one? && !keyword_parameter?(parameters.first)
        argument = args(call).first
        assigned_type, value = owned(argument, env)
        reject(argument, "Results and native errors cannot be assigned through a setter") if affine_type?(assigned_type)
        values = [helper_argument(argument, env, assigned_type, "r2r_assigned") + [argument]]
        argument_bindings = []
        prefix = "let r2r_receiver = #{instance}; let r2r_assigned = #{value};"
        instance = "r2r_receiver"
      else
        values, argument_bindings = bound_helper_arguments(call, parameters, env)
      end
      check_contract_inputs(method, values)
      key = [owner, method.name]
      @method_map&.link(@helper_compiling&.last, key)
      @effects&.resolve(call, key, method)
      reject(call, "recursive method #{call.name}") if @helper_compiling&.include?(key)
      signature = values.map(&:first)
      @helper_signatures ||= {}
      @helper_compiling ||= []
      function = "obj_#{owner}_#{app_helper_name(method)}"
      if @helper_signatures.key?(key)
        helper_argument_mismatch(call, parameters, @helper_signatures[key], values) unless @helper_signatures[key] == signature
      else
        @helper_signatures[key] = signature
        compile_app_helper(method, parameters, signature, key: key, function: function, extra_env: extra_env, receiver: receiver)
      end
      receiver_name = instance
      if instance && argument_bindings.any?
        receiver_name = fresh_owned_name("r2r_receiver")
        argument_bindings.unshift([receiver_name, instance])
      end
      invocation = "#{function}(#{[receiver_name, *values.map { |value| value[1] }].compact.join(', ')})"
      invocation = with_argument_bindings(argument_bindings, invocation)
      return [@helper_returns.fetch(key), invocation] unless assignment
      [assigned_type, "{ #{prefix} #{invocation}; r2r_assigned }"]
    end
  end
end
