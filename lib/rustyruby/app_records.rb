require "prism"
require_relative "record_nil_fields"

module RustyRuby
  # Binds the arguments of a Struct or Data constructor call, or of Data#with
  # (kind :with), to fields the way CRuby does, from the syntax alone.
  class RecordArguments
    # Field name => argument node, in the order Ruby evaluates the arguments.
    attr_reader :values, :error

    def initialize(kind:, fields:, call:)
      @kind = kind
      @fields = fields
      @supplied = call.arguments&.arguments || []
      @values = {}
      @error = call.block ? "record constructors do not take a block" : bind
    end

    def omitted = @fields - @values.keys

    # CRuby's wording for keywords a Data call lacks or does not accept.
    def self.keyword_error(problem, names)
      "#{problem} keyword#{'s' unless names.one?}: #{names.map(&:inspect).join(', ')}"
    end

    private

    def bind
      return "splat arguments are unsupported in record constructors" if @supplied.any?(Prism::SplatNode)
      return bind_keywords if keywords_only?
      @kind == :with ? unexpected_positional : bind_positional
    end

    def unexpected_positional
      given = @supplied.grep_v(Prism::KeywordHashNode).size
      "wrong number of arguments (given #{given}, expected 0)" unless @supplied.empty?
    end

    def keywords_only? = @supplied.one? && @supplied.first.is_a?(Prism::KeywordHashNode)

    def bind_keywords
      @supplied.first.elements.each do |pair|
        unless pair.is_a?(Prism::AssocNode) && pair.key.is_a?(Prism::SymbolNode)
          return "keyword splats and computed keyword names are unsupported in record constructors"
        end
        field = pair.key.unescaped.to_sym
        return "duplicate keyword: :#{field}" if @values.key?(field)
        @values[field] = pair.value.is_a?(Prism::ImplicitNode) ? pair.value.value : pair.value
      end
      unknown_keywords || missing_keywords
    end

    # A Struct given keywords after positional arguments stores them as a Hash.
    def bind_positional
      if @kind == :data && @supplied.last.is_a?(Prism::KeywordHashNode)
        return "Data constructors take positional or keyword arguments, not both"
      end
      if @supplied.size > @fields.size
        return "struct size differs" if @kind == :struct
        return "wrong number of arguments (given #{@supplied.size}, expected 0..#{@fields.size})"
      end
      @fields.zip(@supplied).each { |field, node| @values[field] = node if node }
      missing_keywords
    end

    def unknown_keywords
      unknown = @values.keys - @fields
      return if unknown.empty?
      return "unknown keywords: #{unknown.join(', ')}" if @kind == :struct
      self.class.keyword_error("unknown", unknown)
    end

    # Only a Data constructor requires every field.
    def missing_keywords
      self.class.keyword_error("missing", omitted) if @kind == :data && omitted.any?
    end
  end

  # Struct and Data records. Both are handles to one Rust struct, so a record
  # can contain another of its own type. A Data handle is immutable. A Struct
  # handle is shared and mutable: a write through any alias is seen by all.
  module AppRecords
    RECORD_SELF = Object.new.freeze
    RECORD_INITIALIZE = Object.new.freeze

    def declare_record(node)
      call = node.value
      reject(node, "expected Data.define or Struct.new with literal fields") unless
        call.is_a?(Prism::CallNode) && call.receiver.is_a?(Prism::ConstantReadNode) &&
        ((call.receiver.name == :Data && call.name == :define) || (call.receiver.name == :Struct && call.name == :new))
      kind = call.receiver.name == :Struct ? :struct : :data
      reject(call, "Struct.new requires at least one field symbol") if kind == :struct && args(call).empty?
      fields = args(call).map do |arg|
        reject(arg, "expected a simple field symbol") unless arg.is_a?(Prism::SymbolNode) && arg.unescaped.match?(/\A[a-z_][a-z0-9_]*\z/)
        arg.unescaped.to_sym
      end
      reject(node, "duplicate record or field") if fields.uniq != fields || @records.key?(node.name) || @objects.key?(node.name) ||
        @components.key?(node.name) || @native_imports.key?(node.name) || %i[Struct Data].include?(node.name)
      @records[node.name] = {node: node, fields: fields, kind: kind, methods: record_methods(call.block, fields)}
    end

    # A field that is ever nil must be Optional from its first use, so every
    # constructor call, nil assignment and nil given to with is found before compiling.
    def collect_record_uses(program)
      collect_record_constructions(program)
      @record_nil_fields.collect(program)
    end

    def collect_record_constructions(node)
      if node.is_a?(Prism::CallNode) && %i[new []].include?(node.name) && node.receiver.is_a?(Prism::ConstantReadNode)
        @record_constructions[node.receiver.name] << node
      end
      node.compact_child_nodes.each { |child| collect_record_constructions(child) }
    end

    def record_expr(call, env)
      record_constructor(call, env) || record_assignment(call, env) || record_method_call(call, env) || record_field(call, env) ||
        record_builtin(call, env)
    end

    # Point.new, Point[...] and Point.members, before a handler that would read Point as a value.
    def record_class_expr(call, env)
      record = @records[call.receiver.name] if call.receiver.is_a?(Prism::ConstantReadNode)
      return unless record
      return record_constructor(call, env) unless call.name == :members
      reject(call, "members takes no arguments") unless args(call).empty? && !call.block
      record_members(record)
    end

    def record_derives(record)
      traits = ["Clone"]
      traits << "PartialEq" if record[:kind] == :data && record[:types].all? { |type| equatable?(type) }
      traits.push("Eq", "Hash") if record[:kind] == :data && record[:types].all? { |type| hashable?(type) }
      "#[derive(#{traits.join(', ')})]"
    end

    # Structs can refer to each other in a cycle. Ruby treats a pair it is
    # already comparing as equal, which ends the recursion.
    def struct_equality(name, record)
      return "" unless record[:kind] == :struct && record[:types].all? { |type| equatable?(type) }
      fields = record[:fields].map { |field| "self.f_#{field} == other.f_#{field}" }
      <<~RUST.chomp

        impl PartialEq for R_#{name} {
            fn eq(&self, other: &Self) -> bool {
                thread_local! { static COMPARING: std::cell::RefCell<Vec<(usize, usize)>> = std::cell::RefCell::new(Vec::new()); }
                let pair = (self as *const Self as usize, other as *const Self as usize);
                if COMPARING.with(|comparing| comparing.borrow().contains(&pair)) { return true; }
                COMPARING.with(|comparing| comparing.borrow_mut().push(pair));
                let equal = #{fields.join(' && ')};
                COMPARING.with(|comparing| comparing.borrow_mut().pop());
                equal
            }
        }
      RUST
    end

    # Ruby changes the Struct's own Array. A field read copies the value, so
    # the change is made to the copy and stored back in the field. Only the
    # change itself may run while the copy is out: the arguments run first, so
    # a change they make to the field, even inside a method, is kept.
    def struct_field_mutation(call, env)
      read = call.receiver
      return unless read.is_a?(Prism::CallNode) && read.receiver && args(read).empty? && !read.block &&
        !call.safe_navigation? && !read.safe_navigation?
      return unless @records.each_value.any? { |record| record[:kind] == :struct && record[:fields].include?(read.name) }
      name, handle = present_record(read, read.name, *borrowing(read.receiver, env))
      return unless @records[name]&.fetch(:kind) == :struct
      type = record_field_type(name, read.name)
      return unless type.is_a?(Array) && %i[vec set].include?(type.first) && mutates_copy?(type, call.name)
      reject_field_replacement(call.arguments, read.name) if call.arguments
      call, env, bindings = arguments_bound_first(call, env)
      local = fresh_owned_name("r2r_field").to_sym
      result, code = yield call_on_local(call, local), env.merge(local => type)
      [result, "{ let r2r_owner = std::rc::Rc::clone(#{handle}); #{bindings}" \
               "let mut #{var(local)} = r2r_owner.borrow().f_#{read.name}.clone(); " \
               "let r2r_result = #{code}; r2r_owner.borrow_mut().f_#{read.name} = #{var(local)}; r2r_result }"]
    end

    # Ruby would change the Array it read before the argument ran, not the
    # one the argument stored, so the two programs would disagree. A field
    # holds its Array by value, so the generated code cannot tell a
    # replacement from an in-place change and must refuse the program.
    def reject_field_replacement(arguments, field)
      setter = :"#{field}="
      assignment = field_assignment(arguments, setter, Set.new)
      return unless assignment
      message = if writes_field?(assignment, setter)
                  "an argument cannot assign #{field} while it is being changed; assign it to a local first"
                else
                  "an argument calls #{assignment.name}, which can assign #{field} while it is being changed; " \
                    "assign its result to a local first"
                end
      reject(assignment, message)
    end

    # The first write to the field under node, or the first call to a method
    # that can write it. Methods are matched by name alone, so a safe method
    # that shares a name with an unsafe one is refused too.
    def field_assignment(node, setter, checked_methods)
      return node if writes_field?(node, setter)
      if node.is_a?(Prism::CallNode)
        name = node.name
        # Record[...] runs the same initializer as Record.new. Ordinary
        # indexing must not mask that constructor in checked_methods.
        name = :new if name == :[] && node.receiver.is_a?(Prism::ConstantReadNode) && @records.key?(node.receiver.name)
        if checked_methods.add?(name) && methods_named(name).any? { |method| field_assignment(method, setter, checked_methods) }
          return node
        end
      end
      node.compact_child_nodes.each do |child|
        found = field_assignment(child, setter, checked_methods)
        return found if found
      end
      nil
    end

    def writes_field?(node, setter)
      case node
      when Prism::CallNode then node.name == setter
      when Prism::CallOperatorWriteNode, Prism::CallOrWriteNode, Prism::CallAndWriteNode then node.write_name == setter
      else false
      end
    end

    # Every method a call of this name might run; new runs initialize.
    def methods_named(name)
      names = name == :new ? [name, :initialize] : [name]
      owners = [@methods, *@records.each_value.map { |record| record[:methods] },
                *@objects.each_value.map { |object| object[:methods] }]
      owners.flat_map { |methods| methods.values_at(*names) }.compact
    end

    # Binds each argument to a local, in order, and returns the call that reads those locals.
    def arguments_bound_first(call, env)
      return [call, env, ""] unless call.arguments
      bound_env = env.dup
      bindings = +""
      locals = call.arguments.arguments.map do |argument|
        type, code = owned(argument, env)
        name = fresh_owned_name("r2r_field_argument").to_sym
        bound_env[name] = type
        bindings << "let #{var(name)} = #{code}; "
        local_read(name, argument)
      end
      bound_call = call.copy(arguments: call.arguments.copy(arguments: locals))
      @source_origins[bound_call] = location_for(call)
      [bound_call, bound_env, bindings]
    end

    def uses_record_self?(node, name)
      return true if node.is_a?(Prism::SelfNode)
      record = @records.fetch(name)
      node.is_a?(Prism::CallNode) && node.receiver.nil? && (record[:fields].include?(node.name) || record[:methods].key?(node.name))
    end

    # A Data record whose fields can all be hashed can be a Hash key, a Set
    # member or a uniq item. A Struct cannot: its fields can change.
    def hashable_record?(type)
      return false unless @records.key?(type) && hashable?(type)
      @hashed_records << type
      true
    end

    # In a record's initialize, super builds the record from its arguments.
    def record_super(node, env)
      name = env[RECORD_INITIALIZE]
      reject(node, "super is supported only in a record's initialize") unless name
      node = forwarded_super(node, name) if node.is_a?(Prism::ForwardingSuperNode)
      construct_record(node, name, env)
    end

    # Ruby compares records field by field with ==.
    def record_equality(operator, left_term, right_term)
      name, left = left_term
      other, right = right_term
      return unless name == other && @records.key?(name) && equatable?(name)
      @compared_records << name
      "(#{left} #{operator} #{right})"
    end

    def record_rust_type(name)
      @records.fetch(name)[:kind] == :struct ? "std::rc::Rc<std::cell::RefCell<R_#{name}>>" : "std::sync::Arc<R_#{name}>"
    end

    def unresolved_optional?(type) = type.is_a?(Array) && type.first == :option && type.last.nil?

    def holds_unresolved_optional?(type)
      type.is_a?(Array) && (unresolved_optional?(type) || type.any? { |part| holds_unresolved_optional?(part) })
    end

    # A field that only ever held nil still needs a concrete Rust type.
    def settle_always_nil_fields
      @records.each_value do |record|
        record[:types]&.each { |type| type[1] = :nil if unresolved_optional?(type) }
      end
      reject_late_field_types
    end

    # A field with no type yet is assumed comparable and hashable. A value
    # stored in it later can prove otherwise.
    def reject_late_field_types
      @compared_records.each do |name|
        reject(@records.fetch(name)[:node], "#{name} is compared with == but has a field that cannot be compared") unless equatable?(name)
      end
      @hashed_records.each do |name|
        reject(@records.fetch(name)[:node], "#{name} is used as a Hash key, Set member or uniq item but has a field that cannot be hashed") unless hashable?(name)
      end
    end

    def inspect_record(name, code)
      record_text(name, :inspect, code) || default_record_inspection(name, code)
    end

    # Ruby's to_s for a record ignores a custom inspect.
    def interpolate_record(name, code)
      record_text(name, :to_s, code) || default_record_inspection(name, code)
    end

    # Formatting one record can ask for the function of another.
    def record_inspector_items
      if @persistent_locals
        # A live REPL session must keep every definition it has compiled.
        @records.each { |name, record| @record_inspectors << name if record[:types] }
      end
      items = {}
      until (pending = @record_inspectors.to_a - items.keys).empty?
        pending.each { |name| items[name] = record_inspector_source(name) }
      end
      items.values
    end

    # A Struct handle is not thread-safe, so none may enter a parallel block.
    def reject_struct_across_threads(node, type)
      return unless holds_struct?(type)
      reject(node, "Parallel.map cannot share a mutable Struct between threads; use Data.define for values that cross threads")
    end

    def reject_struct_capture(node, env)
      reject_struct_across_threads(node, env[node.name]) if node.is_a?(Prism::LocalVariableReadNode) && node.depth.positive?
      reject_struct_across_threads(node, env[RECORD_SELF]) if env[RECORD_SELF] && uses_record_self?(node, env[RECORD_SELF])
      node.compact_child_nodes.each { |child| reject_struct_capture(child, env) }
    end

    def record_compound_assignment(node, env)
      return unless node.is_a?(Prism::CallOperatorWriteNode) && node.receiver && !node.safe_navigation?
      type, borrowed = borrowing(node.receiver, env)
      return unless @records.key?(optional_value?(type) ? type.last : type)
      name, receiver = present_record(node, node.read_name, type, borrowed)
      field = node.read_name
      type = record_field_type(name, field)
      reject(node, "compound assignment is supported only for Struct fields") unless type
      reject_data_write(node, name, field)
      result, updated = binary_operation(node, node.binary_operator, [type, "r2r_current"], owned(node.value, env))
      type_mismatch(node.value, type, result, context: "field #{field}") unless result == type
      [type, "{ let r2r_record = std::rc::Rc::clone(#{receiver}); let r2r_current = r2r_record.borrow().f_#{field}.clone(); " \
             "let r2r_updated = #{updated}; r2r_record.borrow_mut().f_#{field} = r2r_updated.clone(); r2r_updated }"]
    end

    private

    def record_methods(block, fields)
      return {} unless block
      reject(block, "expected a do...end block of instance methods") unless
        block.is_a?(Prism::BlockNode) && block.parameters.nil? && (block.body.nil? || block.body.is_a?(Prism::StatementsNode))
      (block.body&.body || []).to_h do |member|
        reject(member, "expected an instance method in a record block") unless member.is_a?(Prism::DefNode) && !member.receiver
        accessor = member.name.to_s.delete_suffix("=").to_sym
        reject(member, "redefining the accessor for field #{accessor} is not supported") if fields.include?(accessor)
        [member.name, member]
      end
    end

    def record_constructor(call, env)
      name = call.receiver.name if %i[new []].include?(call.name) && call.receiver.is_a?(Prism::ConstantReadNode)
      record = @records[name]
      return unless record
      record[:methods][:initialize] ? initialized_record(call, name, env) : construct_record(call, name, env)
    end

    # Record.new with a custom initialize calls it; its closing super builds the record.
    def initialized_record(call, name, env)
      record = @records.fetch(name)
      method = record[:methods][:initialize]
      call = data_initialize_call(call, name, method) if record[:kind] == :data
      type, code = instance_method_call(call, env, owner: name, method: method, instance: nil, receiver: nil,
        extra_env: {RECORD_INITIALIZE => name})
      reject(method, "initialize must end by calling super") unless type == name
      [type, code]
    end

    # Data.new turns positional arguments into keywords before calling initialize.
    def data_initialize_call(call, name, method)
      fields = @records.fetch(name)[:fields]
      supplied = args(call)
      keywords = supplied.last if supplied.last.is_a?(Prism::KeywordHashNode)
      positional = keywords ? supplied[0...-1] : supplied
      reject(call, "Data constructors take positional or keyword arguments, not both") if keywords && positional.any?
      reject(call, "wrong number of arguments (given #{positional.size}, expected 0..#{fields.size})") if positional.size > fields.size
      given = keywords ? keywords.elements.filter_map { |pair| pair.key.unescaped.to_sym if pair.is_a?(Prism::AssocNode) && pair.key.is_a?(Prism::SymbolNode) } : fields.first(positional.size)
      parameters = helper_parameters(method)
      reject(method, "a Data initialize takes only keyword parameters") unless parameters.all? { |parameter| keyword_parameter?(parameter) }
      unknown = given - parameters.map(&:name)
      reject(call, RecordArguments.keyword_error("unknown", unknown)) if unknown.any?
      missing = parameters.grep(Prism::RequiredKeywordParameterNode).map(&:name) - given
      reject(call, RecordArguments.keyword_error("missing", missing)) if missing.any?
      return call if keywords || positional.empty?
      generated_keyword_call("#{name}.new(#{given.map { |field| "#{field}: nil" }.join(', ')})", [], call, given.zip(positional).to_h)
    end

    # Parses a generated call and puts real argument nodes in place of its nil keyword values.
    def generated_keyword_call(source, locals, origin, replacements)
      call = Prism.parse(source, scopes: [locals]).value.statements.body.first
      locate_generated(call, [location_for(origin)])
      hash = call.arguments.arguments.first
      pairs = hash.elements.map { |pair| replacements.key?(pair.key.unescaped.to_sym) ? pair.copy(value: replacements.fetch(pair.key.unescaped.to_sym)) : pair }
      keywords = hash.copy(elements: pairs)
      arguments = call.arguments.copy(arguments: [keywords])
      call = call.copy(arguments: arguments)
      [call, arguments, keywords, *pairs].each { |node| @source_origins[node] = location_for(origin) }
      call
    end

    # Bare super passes the parameters of initialize on unchanged.
    def forwarded_super(node, name)
      parameters = helper_parameters(@records.fetch(name)[:methods][:initialize])
      arguments = parameters.map { |parameter| keyword_parameter?(parameter) ? "#{parameter.name}: #{parameter.name}" : parameter.name.to_s }
      explicit = Prism.parse("super(#{arguments.join(', ')})", scopes: [parameters.map(&:name)]).value.statements.body.first
      locate_generated(explicit, [location_for(node)])
      explicit
    end

    def construct_record(call, name, env)
      record = @records.fetch(name)
      arguments = RecordArguments.new(kind: record[:kind], fields: record[:fields], call: call)
      reject(call, arguments.error) if arguments.error
      values = arguments.values.transform_values { |node| record_argument(node, env) }
      reject(call, "Results and native errors cannot be stored in records yet") if values.each_value.any? { |type, _| affine_type?(type) }
      record[:types] ||= initial_record_types(name, record, values)
      supplied = values.map { |field, (type, value)| [field, type, value] }
      assignments = (supplied + arguments.omitted.map { |field| [field, :nil, nil] }).map do |field, type, value|
        stored = record_field_value(name, field, type, value)
        reject(call, "inconsistent record field types") unless stored
        "f_#{field}: #{stored}"
      end
      literal = "R_#{name} { #{assignments.join(', ')} }"
      [name, record[:kind] == :struct ? "std::rc::Rc::new(std::cell::RefCell::new(#{literal}))" : "std::sync::Arc::new(#{literal})"]
    end

    def record_argument(node, env)
      node.is_a?(Prism::KeywordHashNode) ? hash_literal(node, env) : owned(node, env)
    end

    # The first construction fixes the field types.
    def initial_record_types(name, record, values)
      optional = nilable_fields(name, record, values)
      record[:fields].map do |field|
        type = values.dig(field, 0)
        next type unless optional.include?(field)
        # The same type object: a field filled from another untyped field takes whatever type that one gets.
        next type if type.is_a?(Array) && type.first == :option
        [:option, type == :nil ? nil : type]
      end
    end

    def nilable_fields(name, record, values)
      initialize = record[:methods][:initialize]
      constructions = initialize ? super_calls(initialize) : @record_constructions[name]
      calls = constructions.map { |call| RecordArguments.new(kind: record[:kind], fields: record[:fields], call: call) }
      record[:fields].select do |field|
        given = values.dig(field, 0)
        given.nil? || given == :nil || @record_nil_fields.include?(name, record[:kind], field) ||
          calls.any? { |call| !call.error && (call.omitted.include?(field) || call.values[field].is_a?(Prism::NilNode)) }
      end
    end

    def super_calls(node)
      found = node.is_a?(Prism::SuperNode) ? [node] : []
      found + node.compact_child_nodes.flat_map { |child| super_calls(child) }
    end

    # Rust for storing a value in a field, or nil when the types disagree.
    # A nil value is the omitted argument of a Struct constructor.
    def record_field_value(name, field, type, value)
      expected = record_field_type(name, field)
      if expected.is_a?(Array) && expected.first == :option
        return value ? "{ let _ = #{value}; None }" : "None" if type == :nil
        expected[1] ||= type.is_a?(Array) && type.first == :option ? type.last : type
        return "Some(#{value})" if type == expected.last
      end
      value if type == expected
    end

    def record_field_type(name, field)
      record = @records[name]
      index = record && record[:fields].index(field)
      record[:types]&.fetch(index) if index
    end

    def reject_data_write(node, name, field)
      return if @records.fetch(name)[:kind] == :struct
      reject(node, "Data records are immutable; #{name} has no #{field}= method")
    end

    # Ruby raises NoMethodError only if an Optional record is nil when used.
    def present_record(node, method_name, type, receiver)
      return [type, receiver] unless type.is_a?(Array) && type.first == :option && @records.key?(type.last)
      [type.last, "&#{checked_runtime_value(node, "(#{receiver}).clone()", "undefined method '#{method_name}' for nil")}"]
    end

    def record_assignment(call, env)
      return unless call.receiver && call.attribute_write? && args(call).one? && !call.receiver.is_a?(Prism::ConstantReadNode)
      field = call.name.to_s.delete_suffix("=").to_sym
      return unless @records.each_value.any? { |record| record[:fields].include?(field) }
      name, receiver = borrowing(call.receiver, env)
      expected = record_field_type(name, field)
      return unless expected
      reject_data_write(call, name, field)
      type, value = owned(args(call).first, env)
      reject(call, "Results and native errors cannot be stored in records yet") if affine_type?(type)
      stored = record_field_value(name, field, type, "r2r_value.clone()")
      type_mismatch(args(call).first, expected, type, context: "field #{field}") unless stored
      [type, "{ let r2r_record = std::rc::Rc::clone(#{receiver}); let r2r_value = #{value}; " \
             "r2r_record.borrow_mut().f_#{field} = #{stored}; r2r_value }"]
    end

    # The record a call is sent to: an explicit receiver, or self in a record method.
    def record_receiver(call, env)
      return borrowing(call.receiver, env) if call.receiver
      [env[RECORD_SELF], "this"] if env[RECORD_SELF]
    end

    def record_method_call(call, env)
      return if call.block || call.receiver.is_a?(Prism::ConstantReadNode)
      return unless @records.each_value.any? { |record| record[:methods].key?(call.name) }
      name, instance = record_receiver(call, env)
      method = @records[name]&.dig(:methods, call.name)
      return unless method
      instance_method_call(call, env, owner: name, method: method, instance: instance,
        receiver: "this: &#{record_rust_type(name)}", extra_env: {RECORD_SELF => name})
    end

    def record_field(call, env)
      return unless !call.block && args(call).empty? && @records.each_value.any? { |record| record[:fields].include?(call.name) }
      name, receiver = record_receiver(call, env)
      type = record_field_type(name, call.name)
      return unless type
      @record_field_reads.add(call)
      if @records.fetch(name)[:kind] == :struct
        # Copy the value out so the borrow ends before any later write.
        return [type, "{ let r2r_field = (#{receiver}).borrow().f_#{call.name}.clone(); r2r_field }"]
      end
      field = "(#{receiver}).f_#{call.name}"
      [:int, :float, :u64, :bool].include?(type) ? [type, field] : [[:ref, type], "&#{field}"]
    end

    def record_members(record)
      [[:vec, :symbol], "vec![#{record[:fields].map { |field| symbol_value(field.to_s).last }.join(', ')}]"]
    end

    # The methods Ruby gives every record, unless a field or the block defines the name.
    def record_builtin(call, env)
      return unless !call.block && %i[with members inspect to_s eql? hash].include?(call.name)
      name, receiver = record_receiver(call, env)
      record = @records[name]
      return unless record
      return record_with(call, env, name, receiver) if call.name == :with
      if call.name == :eql?
        reject(call, "eql? takes one argument") unless args(call).one?
        return binary_operation(call, :==, [name, "(*#{receiver}).clone()"], owned(args(call).first, env))
      end
      reject(call, "#{call.name} takes no arguments") unless args(call).empty?
      case call.name
      when :members then [[:vec, :symbol], "{ let _ = #{receiver}; #{record_members(record).last} }"]
      when :inspect then [:string, inspect_record(name, receiver)]
      when :to_s then [:string, interpolate_record(name, receiver)]
      when :hash
        reject(call, "hash is supported only for a Data record whose fields can all be hashed") unless hashable_record?(name)
        [:int, "{ use std::hash::{Hash, Hasher}; let mut r2r_hasher = std::collections::hash_map::DefaultHasher::new(); (#{receiver}).hash(&mut r2r_hasher); r2r_hasher.finish() as i64 }"]
      end
    end

    # Data#with copies the record, replacing the fields given by keyword.
    def record_with(call, env, name, receiver)
      record = @records.fetch(name)
      reject(call, "undefined method 'with' for an instance of #{name}") unless record[:kind] == :data
      arguments = RecordArguments.new(kind: :with, fields: record[:fields], call: call)
      reject(call, arguments.error) if arguments.error
      return reinitialized_record(call, env, name, receiver, arguments.values) if record[:methods][:initialize] && arguments.values.any?
      bindings = []
      replaced = arguments.values.map do |field, node|
        type, value = owned(node, env)
        reject(node, "Results and native errors cannot be stored in records yet") if affine_type?(type)
        bindings << "let r2r_with_#{field} = #{value};"
        stored = record_field_value(name, field, type, "r2r_with_#{field}")
        type_mismatch(node, record_field_type(name, field), type, context: "field #{field}") unless stored
        "f_#{field}: #{stored}"
      end
      original = "std::sync::Arc::clone(#{receiver})"
      return [name, original] if replaced.empty?
      [name, "{ let r2r_original = #{original}; #{bindings.join(' ')} std::sync::Arc::new(R_#{name} { #{replaced.join(', ')}, ..(*r2r_original).clone() }) }"]
    end

    # With a custom initialize, with passes every field through it again.
    def reinitialized_record(call, env, name, receiver, replacements)
      original = fresh_owned_name("r2r_with_original").to_sym
      kept = @records.fetch(name)[:fields] - replacements.keys
      keywords = replacements.keys.map { |field| "#{field}: nil" } + kept.map { |field| "#{field}: #{original}.#{field}" }
      construction = generated_keyword_call("#{name}.new(#{keywords.join(', ')})", [original], call, replacements)
      type, code = record_constructor(construction, env.merge(original => name))
      [type, "{ let #{var(original)} = std::sync::Arc::clone(#{receiver}); #{code} }"]
    end

    EQUATABLE = %i[int float u64 bool string symbol date time nil json].freeze
    HASHABLE = %i[int u64 bool string symbol date nil].freeze

    def hashable?(type, visited = Set.new)
      return true if unresolved_optional?(type) || !visited.add?(type)
      return %i[option vec pair].include?(type.first) && type.drop(1).all? { |part| hashable?(part, visited) } if type.is_a?(Array)
      record = @records[type]
      return HASHABLE.include?(type) unless record
      record[:kind] == :data && record[:types].to_a.all? { |field| hashable?(field, visited) }
    end

    def equatable?(type, visited = Set.new)
      return true if unresolved_optional?(type) || !visited.add?(type)
      return %i[option vec pair].include?(type.first) && type.drop(1).all? { |part| equatable?(part, visited) } if type.is_a?(Array)
      record = @records[type]
      record ? record[:types].to_a.all? { |field| equatable?(field, visited) } : EQUATABLE.include?(type)
    end

    # Rust for the String a record's own to_s or inspect returns, if it defines one.
    def record_text(name, method_name, code)
      method = @records.fetch(name)[:methods][method_name]
      return unless method
      key = [name, method_name]
      function = "obj_#{name}_#{app_helper_name(method)}"
      @helper_signatures ||= {}
      @helper_compiling ||= []
      reject(method, "recursive method #{method_name}") if @helper_compiling.include?(key)
      unless @helper_signatures.key?(key)
        reject(method, "#{method_name} takes no arguments") unless helper_parameters(method).empty?
        @helper_signatures[key] = []
        compile_app_helper(method, [], [], key: key, function: function,
          extra_env: {RECORD_SELF => name}, receiver: "this: &#{record_rust_type(name)}")
      end
      reject(method, "#{method_name} must return a String") unless @helper_returns.fetch(key) == :string
      "{ let r2r_record = #{code}; #{function}(&r2r_record) }"
    end

    # A record can contain itself, so each type is formatted by a Rust function.
    def default_record_inspection(name, code)
      @record_inspectors << name
      return "{ let r2r_record = #{code}; r2r_inspect_#{name}(&r2r_record) }" unless @records.fetch(name)[:kind] == :struct
      "{ let r2r_handle = #{code}; let r2r_record = r2r_handle.borrow(); let r2r_text = r2r_inspect_#{name}(&r2r_record); r2r_text }"
    end

    def record_inspector_source(name)
      record = @records.fetch(name)
      label = record[:kind] == :struct ? "struct" : "data"
      fields = record[:fields].zip(record[:types]).map do |field, type|
        "format!(#{rust_string("#{field}={}")}, #{inspect_value(type, "&record.f_#{field}")})"
      end
      body = <<~RUST.chomp
        let fields: Vec<String> = vec![#{fields.join(', ')}];
            let text = format!(#{rust_string("#<#{label} #{name}{}>")}, if fields.is_empty() { String::new() } else { format!(" {}", fields.join(", ")) });
      RUST
      body = cycle_guarded(name, body) if record[:kind] == :struct
      "fn r2r_inspect_#{name}(record: &R_#{name}) -> String {\n    #{body}\n    text\n}"
    end

    # Only a Struct can form a cycle. Ruby prints one it is already printing as #<struct Name:...>.
    def cycle_guarded(name, body)
      <<~RUST.chomp
        thread_local! { static ACTIVE: std::cell::RefCell<Vec<*const R_#{name}>> = std::cell::RefCell::new(Vec::new()); }
            let address = record as *const R_#{name};
            if ACTIVE.with(|active| active.borrow().contains(&address)) { return #{rust_string("#<struct #{name}:...>")}.to_owned(); }
            ACTIVE.with(|active| active.borrow_mut().push(address));
            #{body}
            ACTIVE.with(|active| active.borrow_mut().pop());
      RUST
    end

    def holds_struct?(type, visited = Set.new)
      return false unless visited.add?(type)
      if type.is_a?(Array)
        parts = type.first == :object ? @objects.fetch(type.last)[:fields].to_h.values : type.drop(1)
        return parts.any? { |part| holds_struct?(part, visited) }
      end
      record = @records[type]
      return false unless record
      record[:kind] == :struct || record[:types].to_a.any? { |field| holds_struct?(field, visited) }
    end
  end
end
