# frozen_string_literal: true

module RustyRuby
  module AppCollectionHints
    # Associate reads with a later insertion in the same lexical scope.
    # Never lower the insertion here: it may be conditional or have side effects.
    def index_collection_writes(node, later = {})
      case node
      when Prism::BlockNode, Prism::DefNode, Prism::ClassNode, Prism::ModuleNode
        later = {}
      when Prism::IfNode
        index_nonempty_guard(node)
      when Prism::LocalVariableWriteNode
        later.delete(node.name)
      when Prism::CallNode
        receiver = node.receiver
        if receiver.is_a?(Prism::LocalVariableReadNode)
          case node.name
          when :<<, :push, :unshift, :[]=, :store
            later[receiver.name] = node
          when :[], :fetch, :key?, :each, :first, :last, :select, :reject, :filter, :map
            @collection_writes[receiver] = later[receiver.name] if later.key?(receiver.name)
          end
        end
      end
      node.compact_child_nodes.reverse_each { |child| index_collection_writes(child, later) }
    end

    # In "if xs.empty? || comparison", both the RHS and the immediate
    # elsif predicate are reached only on the nonempty path. Restrict the
    # proof to simple field comparisons without intervening mutations.
    def index_nonempty_guard(node)
      test = node.predicate
      return unless test.is_a?(Prism::OrNode)
      guard = test.left
      return unless guard.is_a?(Prism::CallNode) && guard.name == :empty? && !guard.block && args(guard).empty?
      return unless guard.receiver.is_a?(Prism::LocalVariableReadNode)
      return unless index_field_comparison(test.right, guard.receiver.name)
      index_field_comparison(node.consequent.predicate, guard.receiver.name) if node.consequent.is_a?(Prism::IfNode)
    end

    def index_field_comparison(test, name)
      return unless test.is_a?(Prism::CallNode) && %i[== != > < >= <=].include?(test.name) && !test.block && args(test).one?
      fields = [test.receiver, args(test).first]
      return unless fields.all? do |field|
        next false unless field.is_a?(Prism::CallNode) && !field.block && args(field).empty?
        item = field.receiver
        item.is_a?(Prism::LocalVariableReadNode) ||
          (item.is_a?(Prism::CallNode) && %i[first last].include?(item.name) && !item.block && args(item).empty? &&
            item.receiver.is_a?(Prism::LocalVariableReadNode) && item.receiver.name == name)
      end
      @guarded_record_fields ||= Set.new.compare_by_identity
      @guarded_record_fields.merge(fields.select { |f| f.receiver.is_a?(Prism::CallNode) })
    end

    def guarded_array_field?(call, env, type)
      return false unless @guarded_record_fields&.include?(call) && optional_value?(type)
      array = env[call.receiver.receiver.name]
      array = array.last if array.is_a?(Array) && %i[ref shared].include?(array.first)
      # Nonempty does not imply a non-nil element in Array[Row?].
      array_type?(array) && array.last == type.last
    end

    def infer_collection_members(node, env)
      write = @collection_writes[node]
      return unless write
      type = env[node.name]
      type = type.last if type.is_a?(Array) && type.first == :shared
      return unless type.is_a?(Array)
      values = args(write)
      if type.first == :vec && !type[1] && %i[<< push unshift].include?(write.name)
        type[1] = insertion_type(values.first, env) if values.one?
      elsif type.first == :hash && %i[[]= store].include?(write.name) && values.size == 2
        type[1] ||= insertion_type(values.first, env)
        type[2] ||= insertion_type(values.last, env)
      end
    end

    # Rust must know the member types before resolving a field on a lookup.
    def collection_annotation(type)
      base = type.is_a?(Array) && type.first == :shared ? type.last : type
      return unless base.is_a?(Array) && %i[vec hash].include?(base.first) && !base[1]
      deferred { base.flatten.include?(nil) ? "" : ": #{rust_type(type)}" }
    end

    def require_array_item(call, type)
      return if array_type?(type) && type.last
      hint = " Add a typed append in the same scope or give the input a parameter type with inline RBS." if array_type?(type)
      reject(call.receiver, "#{call.name} requires a typed Array.#{hint} See rustyrb catalog Array##{call.name}")
    end

    def insertion_type(value, env)
      case value
      when Prism::StringNode then :string
      when Prism::IntegerNode then :int
      when Prism::TrueNode, Prism::FalseNode then :bool
      when Prism::FloatNode then :float
      when Prism::LocalVariableReadNode
        type = env[value.name]
        type = type.last if type.is_a?(Array) && type.first == :ref
        type if %i[string int bool float symbol u64].include?(type) || @records[type]&.fetch(:kind) == :data
      when Prism::CallNode
        return unless value.receiver.is_a?(Prism::LocalVariableReadNode) && !value.block && args(value).empty?
        owner = insertion_type(value.receiver, env)
        field = record_field_type(owner, value.name)
        field if %i[string int bool float symbol u64].include?(field)
      end
    end
  end
end
