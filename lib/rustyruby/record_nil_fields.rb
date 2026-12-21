require "prism"
require "set"

module RustyRuby
  # The record fields a program stores a literal nil in after construction:
  # by assignment for a Struct, or through with for Data. The compiler needs
  # them before it infers any types, because such a field must be Optional
  # from its first use, so they are found from the syntax alone.
  #
  # A nil belongs to the receiver's record when the syntax shows which record
  # that is. Otherwise, as for a method parameter or an Array element, it
  # counts for every record of the kind that could receive it.
  class RecordNilFields
    def initialize
      @fields_by_record = Hash.new { |fields, record| fields[record] = Set.new }
      @fields_by_kind = {struct: Set.new, data: Set.new}
    end

    def include?(record, kind, field)
      @fields_by_kind.fetch(kind).include?(field) || @fields_by_record.fetch(record, Set.new).include?(field)
    end

    # locals maps a local variable to the record it was first assigned, when known.
    def collect(node, locals = {}, self_record = nil)
      case node
      when Prism::DefNode
        locals = {}
      when Prism::BlockNode, Prism::LambdaNode
        locals = locals.except(*node.locals)
      when Prism::ConstantWriteNode
        self_record = node.name if record_definition?(node.value)
      when Prism::LocalVariableWriteNode
        locals[node.name] ||= record_of(node.value, locals, self_record)
      when Prism::CallNode
        collect_nil_stores(node, locals, self_record)
      end
      node.compact_child_nodes.each { |child| collect(child, locals, self_record) }
    end

    private

    def collect_nil_stores(call, locals, self_record)
      if call.attribute_write? && arguments(call).one? && arguments(call).first.is_a?(Prism::NilNode)
        add(record_of(call.receiver, locals, self_record), :struct, call.name.to_s.delete_suffix("=").to_sym)
      elsif call.name == :with && call.receiver
        replaced = RecordArguments.new(kind: :with, fields: [], call: call).values
        record = record_of(call.receiver, locals, self_record)
        replaced.each { |field, value| add(record, :data, field) if value.is_a?(Prism::NilNode) }
      end
    end

    def add(record, kind, field)
      if record
        @fields_by_record[record] << field
      else
        @fields_by_kind.fetch(kind) << field
      end
    end

    # The record a value belongs to, when the syntax shows it; otherwise nil.
    def record_of(node, locals, self_record)
      case node
      when Prism::LocalVariableReadNode then locals[node.name]
      when Prism::SelfNode then self_record
      when Prism::CallNode
        if node.receiver.is_a?(Prism::ConstantReadNode) && %i[new []].include?(node.name)
          node.receiver.name
        elsif node.name == :with && node.receiver
          record_of(node.receiver, locals, self_record)
        end
      end
    end

    def record_definition?(value)
      value.is_a?(Prism::CallNode) && value.receiver.is_a?(Prism::ConstantReadNode) &&
        ((value.receiver.name == :Struct && value.name == :new) || (value.receiver.name == :Data && value.name == :define))
    end

    def arguments(call) = call.arguments&.arguments || []
  end
end
