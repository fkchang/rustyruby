module RatcnPanelInputs
  EDIT_PREFIX = '$input.changed.'

  def self.parse(node, emit, literal_symbol, dialogs)
    args = node.arguments&.arguments || []
    id, options = args
    emit.reject(node, 'input expects a symbol ID and value: bound to a local String') unless
      args.length == 2 && !node.block && literal_symbol.call(id) && options.is_a?(Prism::KeywordHashNode)

    values = {}
    options.elements.each do |pair|
      emit.reject(pair, 'input accepts distinct value:, placeholder: and submit: options') unless
        pair.is_a?(Prism::AssocNode) && pair.key.is_a?(Prism::SymbolNode) &&
        %w[value placeholder submit].include?(pair.key.unescaped) && !values.key?(pair.key.unescaped)
      key = pair.key.unescaped
      value = pair.value
      if key == 'value'
        emit.reject(value, 'input value: must name a local String variable') unless value.is_a?(Prism::LocalVariableReadNode)
        values[key] = value.name.to_s
      else
        emit.reject(value, "input #{key}: expects a single-line literal string") unless
          value.is_a?(Prism::StringNode) && !value.unescaped.match?(/[[:cntrl:]]/)
        values[key] = value.unescaped
      end
    end
    emit.reject(node, 'input requires value: bound to a local String') unless values.key?('value')
    submit = values['submit']
    if submit
      reserved = submit == 'quit' || submit.start_with?(EDIT_PREFIX) ||
        dialogs.keys.any? { |scope| submit == "#{scope}.confirm" || submit == "#{scope}.cancel" }
      emit.reject(node, 'input submit: requires a nonempty action outside reserved outcomes') if reserved || submit.strip.empty?
    end
    [id.unescaped, values.fetch('value'), values.fetch('placeholder', ''), submit || '']
  end
end
