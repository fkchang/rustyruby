use_plugin './ratcn.rb'
use_plugin './input.rb'
use_plugin './table.rb'

module RatcnPanelConfirmations
  def self.parse(nodes, emit, literal_symbol)
    dialogs = {}
    triggers = {}
    nodes.each do |node|
      args = node.arguments&.arguments || []
      id, options = args
      emit.reject(node, 'confirm_dialog expects a symbol ID, on: and title:') unless
        args.length == 2 && !node.block && literal_symbol.call(id) && options.is_a?(Prism::KeywordHashNode)
      id = id.unescaped
      emit.reject(node, "duplicate confirmation dialog ID: #{id}") if dialogs.key?(id)

      values = {}
      description_local = nil
      options.elements.each do |pair|
        emit.reject(pair, 'confirm_dialog accepts distinct on:, title: and description: options') unless
          pair.is_a?(Prism::AssocNode) && pair.key.is_a?(Prism::SymbolNode) &&
          %w[on title description].include?(pair.key.unescaped) && !values.key?(pair.key.unescaped)
        key = pair.key.unescaped
        if key == 'description' && pair.value.is_a?(Prism::LocalVariableReadNode)
          description_local = pair.value.name.to_s
          values[key] = ''
        else
          emit.reject(pair.value, "confirm_dialog #{key}: expects a single-line literal string") unless
            pair.value.is_a?(Prism::StringNode) && !pair.value.unescaped.match?(/[[:cntrl:]]/)
          values[key] = pair.value.unescaped
        end
      end
      trigger = values['on']
      title = values['title']
      emit.reject(node, 'confirm_dialog requires a nonempty on: action and title:') if
        trigger.nil? || trigger.strip.empty? || trigger == 'quit' || trigger.start_with?(RatcnPanelInputs::EDIT_PREFIX, RatcnPanelTables::PICK_PREFIX) || title.nil? || title.strip.empty?
      emit.reject(node, "duplicate confirmation trigger: #{trigger}") if triggers.key?(trigger)
      triggers[trigger] = node
      dialogs[id] = [node, trigger, title, values.fetch('description', ''), description_local]
    end

    dialogs.each_key do |id|
      %w[confirm cancel].each do |outcome|
        trigger = "#{id}.#{outcome}"
        emit.reject(triggers[trigger], "confirmation outcome cannot trigger a dialog: #{trigger}") if triggers.key?(trigger)
      end
    end
    dialogs
  end
end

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
  picker_ids = {}
  inputs = {}
  tables = {}
  literal_symbol = ->(value) { value.is_a?(Prism::SymbolNode) && value.unescaped.match?(/\A[a-z][a-z0-9_]*\z/) }

  declarations, body = block.body.body.partition do |node|
    node.is_a?(Prism::CallNode) && node.receiver.nil? && node.name == :confirm_dialog
  end
  dialogs = RatcnPanelConfirmations.parse(declarations, emit, literal_symbol)

  emit.call(panel, "rust_import 'ratcn::Panel', as: :#{ui}")
  emit.call(panel, "#{done} = false")
  emit.call(panel, "#{ui}.run do |#{session}|")
  dialogs.each do |id, (node, trigger, title, description)|
    args = [id, trigger, title, description].map(&:dump).join(', ')
    emit.call(node, "#{session}.register_confirmation(#{args})")
  end
  emit.call(panel, "until #{done}")
  dialogs.each do |id, (node, _, _, _, description_local)|
    if description_local
      emit.call(node, "#{session}.confirmation_description(#{id.dump}, #{description_local})")
    end
  end
  emit.call(panel, "#{session}.draw do |#{rows}|")
  body.each do |node|
    emit.reject(node, 'expected mount, text, text_lines, input, textarea, searchable, table, confirm_dialog or on_action') unless node.is_a?(Prism::CallNode) &&
      node.receiver.nil? && %i[mount text text_lines input textarea searchable table on_action].include?(node.name)
    args = node.arguments&.arguments || []
    if %i[input textarea].include?(node.name)
      id, name, placeholder, option = RatcnPanelInputs.parse(node, emit, literal_symbol, dialogs)
      emit.reject(node, "duplicate input ID: #{id}") if inputs.key?(id)
      inputs[id] = [node, name]
      emit.call(node, "#{rows}.#{node.name}(#{id.dump}, #{name}, #{placeholder.dump}, #{option})")
      next
    end
    if node.name == :table
      id, records, selected, columns, numeric, parameter = RatcnPanelTables.parse(node, emit, literal_symbol)
      emit.reject(node, "duplicate table ID: #{id}") if tables.key?(id)
      tables[id] = [node, parameter]
      list = emit.fresh_name('table_rows')
      record = emit.fresh_name('record')
      headings = columns.map { |column| column.tr('_', ' ').capitalize }.join("\t").dump
      flags = columns.map { |column| numeric.include?(column) ? '1' : '0' }.join.dump
      emit.call(node, "#{rows}.table(#{id.dump}, #{headings}, #{flags}, #{selected}) do |#{list}|")
      emit.call(node, "#{records}.each do |#{record}|")
      emit.call(node, "#{list}.start(\"\#{#{record}.id}\")")
      columns.each { |column| emit.call(node, "#{list}.cell(\"\#{#{record}.#{column}}\")") }
      emit.call(node, 'end')
      emit.call(node, 'end')
      next
    end
    if node.name == :searchable
      id, options = args
      emit.reject(node, 'searchable expects an ID symbol and choices:') unless
        args.length == 2 && !node.block && literal_symbol.call(id) && options.is_a?(Prism::KeywordHashNode)
      id = id.unescaped
      emit.reject(node, "duplicate searchable picker ID: #{id}") if picker_ids[id]
      picker_ids[id] = true
      keywords = {}
      options.elements.each do |pair|
        emit.reject(pair, 'expected one choices: and optional disabled:') unless
          pair.is_a?(Prism::AssocNode) && pair.key.is_a?(Prism::SymbolNode) &&
          %w[choices disabled].include?(pair.key.unescaped) && !keywords.key?(pair.key.unescaped)
        keywords[pair.key.unescaped] = pair.value
      end
      disabled = keywords['disabled']
      if disabled
        emit.reject(disabled, 'disabled: expects distinct choice ID symbols') unless
          disabled.is_a?(Prism::ArrayNode) && disabled.elements.all?(&literal_symbol) &&
          disabled.elements.map(&:unescaped).uniq.size == disabled.elements.size
      end
      disabled = disabled&.elements&.map(&:unescaped) || []
      choices = keywords['choices']
      if choices.is_a?(Prism::LocalVariableReadNode)
        list = emit.fresh_name('choices')
        key = emit.fresh_name('choice_key')
        label = emit.fresh_name('choice_label')
        emit.call(node, "#{rows}.searchable_from(#{id.dump}, #{disabled.join(' ').dump}) do |#{list}|")
        emit.call(node, "#{choices.name}.each do |#{key}, #{label}|")
        emit.call(node, "#{list}.choice(\"\#{#{key}}\", #{label})")
        emit.call(node, 'end')
        emit.call(node, 'end')
      else
        emit.reject(node, 'choices: expects a literal hash or local hash variable') unless choices.is_a?(Prism::HashNode)
        encoded = {}
        choices.elements.each do |entry|
          emit.reject(entry, 'searchable choices require unique symbol IDs and single-line string labels') unless
            entry.is_a?(Prism::AssocNode) && literal_symbol.call(entry.key) &&
            entry.value.is_a?(Prism::StringNode) && !entry.value.unescaped.strip.empty? &&
            !entry.value.unescaped.match?(/[[:cntrl:]]/) && !encoded.key?(entry.key.unescaped)
          encoded[entry.key.unescaped] = entry.value.unescaped
        end
        emit.reject(node, 'disabled: refers to an unknown literal choice') unless (disabled - encoded.keys).empty?
        labels = encoded.map { |key, label| "#{key}\t#{label}" }.join("\n")
        emit.call(node, "#{rows}.searchable(#{id.dump}, #{disabled.join(' ').dump}, #{labels.dump})")
      end
      next
    end
    emit.reject(node, "#{node.name} requires one argument") unless args.size == 1
    arg = args.first
    if node.name == :on_action
      emit.reject(node, 'on_action requires a nonempty literal ID and a parameterless block') unless
        arg.is_a?(Prism::StringNode) && !arg.unescaped.empty? && arg.unescaped != 'quit' && !arg.unescaped.start_with?(RatcnPanelInputs::EDIT_PREFIX, RatcnPanelTables::PICK_PREFIX) &&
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
        emit.call(node, "#{rows}.#{node.name}(#{arg.slice})")
      end
    end
  end
  dialogs.each_value do |_, trigger|
    emit.reject(actions.fetch(trigger), "confirmation trigger cannot also have an on_action handler: #{trigger}") if actions.key?(trigger)
  end
  emit.call(panel, 'end')
  emit.call(panel, "#{event} = #{session}.read_action")
  emit.call(panel, "if #{event} == 'quit'")
  emit.call(panel, "#{done} = true")
  inputs.each do |id, (node, name)|
    edit_event = "#{RatcnPanelInputs::EDIT_PREFIX}#{id}"
    emit.call(node, "elsif #{event} == #{edit_event.dump}")
    emit.call(node, "#{name} = #{session}.input_value(#{id.dump})")
  end
  tables.each do |id, (node, parameter)|
    pick_event = "#{RatcnPanelTables::PICK_PREFIX}#{id}"
    emit.call(node, "elsif #{event} == #{pick_event.dump}")
    emit.call(node, "#{parameter} = #{session}.table_choice(#{id.dump})")
    node.block.body.body.each { |stmt| stmt.slice.each_line { |line| emit.call(stmt, line.chomp) unless line.strip.empty? } }
  end
  actions.each_value do |node|
    emit.call(node, "elsif #{event} == #{node.arguments.arguments.first.slice}")
    node.block.body.body.each { |stmt| stmt.slice.each_line { |line| emit.call(stmt, line.chomp) } }
  end
  emit.call(panel, 'end')
  emit.call(panel, 'end')
  emit.call(call, 'end')
  true
end
