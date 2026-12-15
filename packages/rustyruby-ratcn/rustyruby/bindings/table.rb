module RatcnPanelTables
  PICK_PREFIX = '$table.selected.'

  def self.parse(node, emit, literal_symbol)
    args = (node.arguments&.arguments || []).dup
    options = args.pop
    emit.reject(node, 'table expects distinct column symbols and keyword options') unless
      options.is_a?(Prism::KeywordHashNode) && !args.empty? && args.all?(&literal_symbol) &&
      args.map(&:unescaped).uniq.size == args.size

    values = {}
    options.elements.each do |pair|
      emit.reject(pair, 'table accepts id:, records:, selected: and numeric: once each') unless
        pair.is_a?(Prism::AssocNode) && pair.key.is_a?(Prism::SymbolNode) &&
        %w[id records selected numeric].include?(pair.key.unescaped) && !values.key?(pair.key.unescaped)
      values[pair.key.unescaped] = pair.value
    end
    id, records, selected = values.values_at('id', 'records', 'selected')
    emit.reject(node, 'table requires a symbol id: and local records: and selected:') unless
      literal_symbol.call(id) && records.is_a?(Prism::LocalVariableReadNode) && selected.is_a?(Prism::LocalVariableReadNode)
    numeric = values['numeric']
    emit.reject(numeric, 'table numeric: expects distinct declared columns') if numeric &&
      (!numeric.is_a?(Prism::ArrayNode) || !numeric.elements.all?(&literal_symbol) ||
        numeric.elements.map(&:unescaped).uniq.size != numeric.elements.size ||
        (numeric.elements.map(&:unescaped) - args.map(&:unescaped)).any?)

    block = node.block
    params = block.parameters.parameters if block.is_a?(Prism::BlockNode) && block.parameters.is_a?(Prism::BlockParametersNode)
    emit.reject(node, 'table requires a one-parameter selection block') unless
      params && params.requireds.one? && params.requireds == params.compact_child_nodes &&
      params.requireds.first.is_a?(Prism::RequiredParameterNode) && block.parameters.locals.empty? && block.body
    [id.unescaped, records.name, selected.name, args.map(&:unescaped),
      numeric&.elements&.map(&:unescaped) || [], params.requireds.first.name]
  end
end
