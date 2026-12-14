use_plugin './ratcn.rb'

rewrite_statement(:run!, receiver_call: :ratcn_panel) do |call, emit|
  panel = call.receiver
  emit.reject(call, 'ratcn_panel and run! take no arguments') if panel.arguments || call.arguments || call.block
  block = panel.block
  emit.reject(panel, 'ratcn_panel requires a parameterless block') unless
    block.is_a?(Prism::BlockNode) && !block.parameters && block.body
  ui = emit.fresh_constant('Panel')
  session = emit.fresh_name('session')
  rows = emit.fresh_name('rows')
  control = emit.fresh_name('control')
  event = emit.fresh_name('event')
  done = emit.fresh_name('done')
  actions = {}
  picker_declared = false
  literal_symbol = ->(value) { value.is_a?(Prism::SymbolNode) && value.unescaped.match?(/\A[a-z][a-z0-9_]*\z/) }

  emit.call(panel, "rust_import 'ratcn::Panel', as: :#{ui}")
  emit.call(panel, "#{done} = false")
  emit.call(panel, "#{ui}.run do |#{session}|")
  emit.call(panel, "until #{done}")
  emit.call(panel, "#{session}.draw do |#{rows}|")
  block.body.body.each do |node|
    emit.reject(node, 'expected mount, text, searchable or on_action') unless node.is_a?(Prism::CallNode) &&
      node.receiver.nil? && %i[mount text searchable on_action].include?(node.name)
    args = node.arguments&.arguments || []
    if node.name == :searchable
      emit.reject(node, 'only one searchable declaration is supported') if picker_declared
      id, options = args
      emit.reject(node, 'searchable expects an ID symbol and choices: a literal hash') unless
        args.length == 2 && !node.block && literal_symbol.call(id) &&
        options.is_a?(Prism::KeywordHashNode) && options.elements.one?
      pair = options.elements.first
      emit.reject(options, 'searchable expects choices: a literal hash') unless
        pair.is_a?(Prism::AssocNode) && pair.key.is_a?(Prism::SymbolNode) &&
        pair.key.unescaped == 'choices' && pair.value.is_a?(Prism::HashNode)
      choices = {}
      pair.value.elements.each do |entry|
        emit.reject(entry, 'searchable choices require unique symbol IDs and single-line string labels') unless
          entry.is_a?(Prism::AssocNode) && literal_symbol.call(entry.key) &&
          entry.value.is_a?(Prism::StringNode) && !entry.value.unescaped.strip.empty? &&
          !entry.value.unescaped.match?(/[[:cntrl:]]/) && !choices.key?(entry.key.unescaped)
        choices[entry.key.unescaped] = entry.value.unescaped
      end
      encoded = choices.map { |key, label| "#{key}\t#{label}" }.join("\n")
      emit.call(node, "#{rows}.searchable(#{id.unescaped.dump}, #{encoded.dump})")
      picker_declared = true
      next
    end
    emit.reject(node, "#{node.name} requires one argument") unless args.size == 1
    arg = args.first
    if node.name == :on_action
      emit.reject(node, 'on_action requires a nonempty literal ID and a parameterless block') unless
        arg.is_a?(Prism::StringNode) && !arg.unescaped.empty? && arg.unescaped != 'quit' &&
        node.block.is_a?(Prism::BlockNode) && !node.block.parameters && node.block.body
      emit.reject(node, 'duplicate action ID') if actions.key?(arg.unescaped)
      actions[arg.unescaped] = node
    else
      emit.reject(node, "#{node.name} takes no block") if node.block
      if node.name == :mount
        emit.call(node, "(#{arg.slice}).each do |#{control}|")
        emit.call(node, "if #{control}.kind == 'checkbox'")
        emit.call(node, "#{rows}.checkbox(#{control}.id, #{control}.label, #{control}.checked)")
        emit.call(node, "elsif #{control}.kind == 'button'")
        emit.call(node, "#{rows}.button(#{control}.id, #{control}.label)")
        emit.call(node, 'else')
        emit.call(node, "#{rows}.unsupported_control(#{control}.kind)")
        emit.call(node, 'end')
        emit.call(node, 'end')
      else
        emit.call(node, "#{rows}.text(#{arg.slice})")
      end
    end
  end
  emit.call(panel, 'end')
  emit.call(panel, "#{event} = #{session}.read_action")
  emit.call(panel, "if #{event} == 'quit'")
  emit.call(panel, "#{done} = true")
  actions.each_value do |node|
    emit.call(node, "elsif #{event} == #{node.arguments.arguments.first.slice}")
    node.block.body.body.each { |stmt| stmt.slice.each_line { |line| emit.call(stmt, line.chomp) } }
  end
  emit.call(panel, 'end')
  emit.call(panel, 'end')
  emit.call(call, 'end')
  true
end
