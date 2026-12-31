module RustyRuby
  module AppDiagnostics
    TYPE_NAMES = {int: "Integer", u64: "UnsignedInteger", float: "Float", string: "String", symbol: "Symbol", bool: "Boolean", nil: "Nil", unit: "Unit", json: "JSON value", io_error: "IOError", time: "Time", date: "Date", random: "Random"}.freeze

    def type_name(type)
      type = value_type(type)
      return TYPE_NAMES.fetch(type, type ? type.to_s : "unknown type") unless type.is_a?(Array)
      case type.first
      when :result then "Result.of(#{type_name(type[1])}, #{type_name(type[2])})"
      when :ref, :shared then type_name(type.last)
      when :enumerator then "Enumerator<#{type_name(type[1])}>"
      when :vec then "Array<#{type_name(type.last)}>"
      when :hash then "Hash.of(#{type_name(type[1])}, #{type_name(type[2])})#{type[3] ? ' (with default)' : ''}"
      when :set then "Set<#{type_name(type[1])}>"
      when :option then "Optional<#{type_name(type.last)}>"
      when :object, :native then type.last.to_s
      when :range then "Integer range"
      when :pair then "Pair<#{type_name(type[1])}, #{type_name(type[2])}>"
      else type.first.to_s
      end
    end

    def type_mismatch(node, expected, actual, context: "value")
      reject(node, "Expected #{type_name(expected)} for #{context}, received #{type_name(actual)}.", kind: :type_mismatch)
    end

    def argument_mismatch(call, parameters, expected, actual)
      index = expected.zip(actual).index { |left, right| left != right }
      type_mismatch(args(call)[index], expected[index], actual[index], context: "argument #{parameters[index].name} to #{call.name}")
    end

    def boolean_condition(node, type)
      hint = if type == :int && node.is_a?(Prism::LocalVariableReadNode)
        "Use an explicit comparison, such as #{node.name} != 0."
      else
        "Use an explicit comparison or a predicate that returns Boolean."
      end
      reject(node, "Condition must be Boolean; received #{type_name(type)}.\n#{hint}", kind: :type_mismatch)
    end

    def optional_value?(type)
      type = type.last while type.is_a?(Array) && %i[ref shared].include?(type.first)
      type.is_a?(Array) && type.first == :option
    end

    def require_present(node, type, operation)
      return unless optional_value?(type)
      reject(node, "#{type_name(type)} may be nil; cannot use #{operation} before checking it.\nUse fetch for a required entry, or bind the lookup to a local and guard it with nil?.", kind: :missing_value)
    end

    def unsupported_call(node, env)
      type = env[node.receiver.name] if node.receiver.is_a?(Prism::LocalVariableReadNode)
      if node.name == :size && node.receiver.is_a?(Prism::InstanceVariableReadNode)
        type = instance_field_read(node.receiver, env)&.first
      end
      suffix = type ? " for #{type_name(type)}" : ""
      repair = Repair.size(node, type)
      repair ||= Repair.each_line(node) if node.equal?(@discarded_expression)
      reject(node, "unsupported call #{node.name}#{suffix}; this call is not implemented for these arguments in rustyruby.", repair: repair)
    end
  end
end
