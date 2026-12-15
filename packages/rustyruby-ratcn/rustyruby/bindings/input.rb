module RatcnPanelInputs
  EDIT_PREFIX = '$input.changed.'

  def self.parse(node, emit, literal_symbol, dialogs)
    kind = node.name
    allowed = kind == :textarea ? %w[value placeholder rows] : %w[value placeholder submit]
    args = node.arguments&.arguments || []
    id, options = args
    emit.reject(node, "#{kind} expects a symbol ID and value: bound to a local String") unless
      args.length == 2 && !node.block && literal_symbol.call(id) && options.is_a?(Prism::KeywordHashNode)

    values = {}
    options.elements.each do |pair|
      emit.reject(pair, "#{kind} accepts distinct #{allowed.join(':, ')}: options") unless
        pair.is_a?(Prism::AssocNode) && pair.key.is_a?(Prism::SymbolNode) &&
        allowed.include?(pair.key.unescaped) && !values.key?(pair.key.unescaped)
      key = pair.key.unescaped
      value = pair.value
      if key == 'value'
        emit.reject(value, "#{kind} value: must name a local String variable") unless value.is_a?(Prism::LocalVariableReadNode)
        values[key] = value.name.to_s
      elsif key == 'rows'
        emit.reject(value, 'textarea rows: expects an integer from 1 through 65535') unless
          value.is_a?(Prism::IntegerNode) && (1..65_535).cover?(value.value)
        values[key] = value.value
      else
        emit.reject(value, "#{kind} #{key}: expects a single-line literal string") unless
          value.is_a?(Prism::StringNode) && !value.unescaped.match?(/[[:cntrl:]]/)
        values[key] = value.unescaped
      end
    end
    emit.reject(node, "#{kind} requires value: bound to a local String") unless values.key?('value')
    submit = values['submit']
    if submit
      reserved = submit == 'quit' || submit.start_with?(EDIT_PREFIX, RatcnPanelTables::PICK_PREFIX) ||
        dialogs.keys.any? { |scope| submit == "#{scope}.confirm" || submit == "#{scope}.cancel" }
      emit.reject(node, 'input submit: requires a nonempty action outside reserved outcomes') if reserved || submit.strip.empty?
    end
    [id.unescaped, values.fetch('value'), values.fetch('placeholder', ''), (kind == :textarea ? values.fetch('rows', 4) : (submit || '').dump)]
  end
end
