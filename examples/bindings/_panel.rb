module StreamWeaverPanel
  def self.install(registry, surface)
    registry.rewrite_statement(:run!, receiver_call: :panel) do |call, emit|
      panel = call.receiver
      statements = lambda do |node|
        block = node.block
        emit.reject(node, 'expected a parameterless block with statements') unless
          block.is_a?(Prism::BlockNode) && !block.parameters && block.body.is_a?(Prism::StatementsNode)
        block.body.body
      end
      literal_id = lambda do |node, origin|
        emit.reject(origin, 'expected an identifier such as :release') unless node.is_a?(Prism::SymbolNode) &&
          node.unescaped.match?(/\A[a-zA-Z_][a-zA-Z0-9_]*\z/)
        node.unescaped
      end
      emit.reject(panel, 'panel and run! take no arguments') if panel.arguments || call.arguments || call.block
      ui = emit.fresh_constant('Panel')
      session = emit.fresh_name('session')
      rows = emit.fresh_name('rows')
      control = emit.fresh_name('control')
      event = emit.fresh_name('event')
      done = emit.fresh_name('done')
      actions = {}
      instances = {}
      emit.call(panel, "rust_import '#{surface}', as: :#{ui}")
      emit.call(panel, "#{done} = false")
      emit.call(panel, "#{ui}.run do |#{session}|")
      emit.call(panel, "until #{done}")
      emit.call(panel, "#{session}.draw do |#{rows}|")
      statements.call(panel).each do |node|
        emit.reject(node, 'expected a control, component or text declaration') unless
          node.is_a?(Prism::CallNode) && !node.receiver
        args = (node.arguments&.arguments || []).dup
        if node.name == :text
          emit.reject(node, 'text expects one value') unless args.size == 1 && !node.block
          emit.call(node, "#{rows}.text(#{args.first.slice})")
          next
        end
        options = args.pop
        pair = options.elements.first if options.is_a?(Prism::KeywordHashNode)
        emit.reject(node, 'component requires id:') unless options.is_a?(Prism::KeywordHashNode) &&
          options.elements.size == 1 && pair.is_a?(Prism::AssocNode) && pair.key.is_a?(Prism::SymbolNode) &&
          pair.key.unescaped == 'id'
        id = literal_id.call(pair.value, node)
        emit.reject(node, "duplicate component ID: #{id}") if instances[id]
        instances[id] = true
        if node.name == :button
          emit.reject(node, 'button expects one label') unless args.size == 1
          emit.call(node, "#{rows}.button('#{id}.press', #{args.first.slice})")
        else
          factory = "#{node.name}(#{args.map(&:slice).join(', ')})"
          emit.call(node, "#{factory}.each do |#{control}|")
          emit.call(node, "if #{control}.kind == 'button'")
          emit.call(node, %Q(#{rows}.button("#{id}.\#{#{control}.id}", #{control}.label)))
          emit.call(node, 'else')
          emit.call(node, "#{rows}.unsupported_control(#{control}.kind)")
          emit.call(node, 'end')
          emit.call(node, 'end')
        end
        next unless node.block
        statements.call(node).each do |handler|
          emit.reject(handler, 'expected on(:event)') unless handler.is_a?(Prism::CallNode) &&
            handler.name == :on && !handler.receiver && handler.arguments&.arguments&.size == 1
          name = literal_id.call(handler.arguments.arguments.first, handler)
          emit.reject(handler, 'button exposes :press') if node.name == :button && name != 'press'
          key = "#{id}.#{name}"
          emit.reject(handler, "duplicate handler: #{key}") if actions.key?(key)
          actions[key] = [handler, statements.call(handler)]
        end
      end
      emit.call(panel, 'end')
      emit.call(panel, "#{event} = #{session}.read_action")
      emit.call(panel, "if #{event} == 'quit'")
      emit.call(panel, "#{done} = true")
      actions.each do |key, (handler, body)|
        emit.call(handler, "elsif #{event} == '#{key}'")
        body.each do |stmt|
          stmt.slice.each_line { |line| emit.call(stmt, line.chomp) unless line.strip.empty? }
        end
      end
      emit.call(panel, 'end')
      emit.call(panel, 'end')
      emit.call(call, 'end')
      true
    end
  end
end
