# Interactive StreamWeaver declarations for the typed Ratatui tutorial adapter.
#
#   tui 'Counter' do
#     view do |frame|
#       box(title: 'Counter', border: :rounded) { text "Count: #{count}" }
#     end
#     on_key('right') { count = count + 1 }
#     on_key('q') { quit }
#   end.run!
#
# The application and event handlers are ordinary Ruby ASTs. This adapter only
# expands the declarations; all terminal operations go through tutorial_ui.rb.

lambda do |call, emit|
  app = call.receiver
  next false unless app.is_a?(Prism::CallNode) && app.receiver.nil? && app.name == :tui

  arguments = ->(node) { node.arguments&.arguments || [] }
  block_body = lambda do |node, label, arity|
    block = node.block
    emit.reject(node, "#{label} requires a block") unless block.is_a?(Prism::BlockNode)
    if arity.zero?
      emit.reject(block, "#{label} takes no block parameters") if block.parameters
      names = []
    else
      params = block.parameters
      parameters = params.parameters if params.is_a?(Prism::BlockParametersNode)
      unless parameters && params.locals.empty? && parameters.requireds.length == arity &&
          parameters.requireds == parameters.compact_child_nodes &&
          parameters.requireds.all? { |parameter| parameter.is_a?(Prism::RequiredParameterNode) }
        emit.reject(block, "#{label} requires #{arity} simple block parameter#{arity == 1 ? '' : 's'}")
      end
      names = parameters.requireds.map(&:name)
    end
    emit.reject(block, "#{label} requires statements") unless block.body.is_a?(Prism::StatementsNode)
    [names, block.body.body]
  end
  options = lambda do |node, allowed, label|
    parts = arguments.call(node).dup
    keywords = parts.last.is_a?(Prism::KeywordHashNode) ? parts.pop : nil
    values = {}
    keywords&.elements&.each do |pair|
      emit.reject(pair, "#{label} requires literal keyword names") unless
        pair.is_a?(Prism::AssocNode) && pair.key.is_a?(Prism::SymbolNode)
      key = pair.key.unescaped.to_sym
      emit.reject(pair.key, "unsupported #{label} option #{key}") if allowed && !allowed.include?(key)
      emit.reject(pair.key, "duplicate #{label} option #{key}") if values.key?(key)
      values[key] = pair.value
    end
    [parts, values]
  end
  symbol = lambda do |node, choices, label|
    emit.reject(node, "#{label} must be one of #{choices.map { |item| ":#{item}" }.join(', ')}") unless
      node.is_a?(Prism::SymbolNode) && choices.include?(node.unescaped.to_sym)
    node.unescaped.to_sym
  end
  declaration = ->(node, name) { node.is_a?(Prism::CallNode) && node.receiver.nil? && node.name == name }

  run_args, run_options = options.call(call, %i[stderr tick_ms], 'run!')
  emit.reject(call, 'run! takes only stderr: true and tick_ms:') unless run_args.empty? && !call.block && !call.safe_navigation?
  if run_options.key?(:stderr)
    emit.reject(run_options[:stderr], 'stderr: must be literal true or false') unless
      run_options[:stderr].is_a?(Prism::TrueNode) || run_options[:stderr].is_a?(Prism::FalseNode)
  end
  if run_options.key?(:tick_ms)
    emit.reject(run_options[:tick_ms], 'tick_ms: must be a positive integer literal') unless
      run_options[:tick_ms].is_a?(Prism::IntegerNode) && run_options[:tick_ms].value.positive?
  end
  emit.reject(app, 'tui requires one title expression') unless arguments.call(app).length == 1 && !app.safe_navigation?
  _app_params, declarations = block_body.call(app, 'tui', 0)
  views = declarations.select { |node| declaration.call(node, :view) }
  emit.reject(app, 'tui requires exactly one view declaration') unless views.length == 1
  declarations.each do |node|
    emit.reject(node, 'expected view, on_key, edit_fields or keys_for') unless
      %i[view on_key edit_fields keys_for].any? { |name| declaration.call(node, name) }
  end
  view = views.first
  emit.reject(view, 'view takes no arguments') unless arguments.call(view).empty?
  view_names, view_nodes = block_body.call(view, 'view', 1)
  emit.reject(view, 'view requires content') if view_nodes.empty?

  handlers = []
  declarations.reject { |node| node == view }.each do |node|
    unless declaration.call(node, :keys_for)
      handlers << [node, nil]
      next
    end
    state = arguments.call(node)
    emit.reject(node, 'keys_for requires a state local') unless state.size == 1 && state.first.is_a?(Prism::LocalVariableReadNode)
    modes = {}
    block_body.call(node, 'keys_for', 0).last.each do |mode|
      value = arguments.call(mode).first if declaration.call(mode, :mode)
      emit.reject(mode, 'expected mode with one string name') unless declaration.call(mode, :mode) &&
        arguments.call(mode).length == 1 && value.is_a?(Prism::StringNode)
      emit.reject(mode, 'duplicate mode name') if modes[value.unescaped]
      modes[value.unescaped] = true
      block_body.call(mode, 'mode', 0).last.each do |handler|
        emit.reject(handler, 'mode expects on_key or edit_fields') unless
          declaration.call(handler, :on_key) || declaration.call(handler, :edit_fields)
        handlers << [handler, "#{state.first.slice} == #{value.slice}"]
      end
    end
  end

  ui = emit.fresh_constant('TutorialUI')
  terminal = emit.fresh_name('terminal')
  frame = view_names.first.to_s
  finished = emit.fresh_name('finished')
  event = emit.fresh_name('key')
  paragraph = emit.fresh_name('paragraph')
  lines = emit.fresh_name('lines')
  title = emit.fresh_name('title')

  widget = lambda do |node|
    next nil unless node.is_a?(Prism::CallNode)
    name = node.name
    next nil unless %i[text_at list panel field clear].include?(name) && node.receiver.nil?
    emit.reject(node, "#{name} takes no block") if node.block
    permitted = case name
    when :text_at then %i[at border style shade title]
    when :panel then %i[at content shade style wrap]
    when :field then %i[at active]
    else [:at]
    end
    parts, opts = options.call(node, permitted, name.to_s)
    counts = {text_at: 1, list: 1, panel: 1, field: 2, clear: 0}
    emit.reject(node, "#{name} requires #{counts.fetch(name)} positional arguments and at:") unless
      parts.length == counts.fetch(name) && opts.key?(:at)
    area = opts.fetch(:at).slice
    if name == :clear
      "#{frame}.clear(#{area})"
    elsif name == :list
      "#{frame}.render_list(#{ui}.rows(#{parts.first.slice}), #{area})"
    elsif name == :field
      emit.reject(node, 'field requires active:') unless opts.key?(:active)
      "#{frame}.render_field(#{parts[0].slice}, #{parts[1].slice}, #{area}, #{opts.fetch(:active).slice})"
    else
      if name == :panel
        emit.reject(node, 'panel shade supports only :dark') if opts.key?(:shade) &&
          symbol.call(opts.fetch(:shade), [:dark], 'panel shade') != :dark
        content = opts.key?(:content) ? opts.fetch(:content).slice : "' '"
        paragraph_expr = "#{ui}.paragraph(#{content})"
        paragraph_expr += '.red' if opts.key?(:style) && symbol.call(opts.fetch(:style), [:red], 'panel style') == :red
        paragraph_expr += '.dark' if opts.key?(:shade)
        if opts.key?(:wrap)
          wrap = opts.fetch(:wrap)
          emit.reject(wrap, 'panel wrap must be literal true or false') unless
            wrap.is_a?(Prism::TrueNode) || wrap.is_a?(Prism::FalseNode)
          paragraph_expr += '.wrapped' if wrap.is_a?(Prism::TrueNode)
        end
        block_expr = "#{ui}.bordered.title(#{parts.first.slice})"
        "#{frame}.clear(#{area}); #{frame}.render(#{paragraph_expr}.block(#{block_expr}), #{area})"
      else
        paragraph_expr = "#{ui}.paragraph(#{parts.first.slice})"
        paragraph_expr += ".#{symbol.call(opts.fetch(:style), %i[green red yellow orange], 'text_at style')}" if opts.key?(:style)
        paragraph_expr += '.dark' if opts.key?(:shade) && symbol.call(opts.fetch(:shade), [:dark], 'text_at shade') == :dark
        border = opts[:border]
        emit.reject(border, 'text_at border must be literal true or false') if border &&
          !border.is_a?(Prism::TrueNode) && !border.is_a?(Prism::FalseNode)
        if border.is_a?(Prism::TrueNode) || opts.key?(:title)
          block_expr = "#{ui}.bordered"
          block_expr += ".title(#{opts.fetch(:title).slice})" if opts.key?(:title)
          paragraph_expr += ".block(#{block_expr})"
        end
        "#{frame}.render(#{paragraph_expr}, #{area})"
      end
    end
  end

  # Preserve original Ruby expressions and map rewritten lines back to the
  # nearest source statement. Prism offsets are bytes, including in UTF-8.
  source = lambda do |node, indent, quit_allowed, widgets = false|
    replacements = []
    visit = lambda do |part, parent|
      if declaration.call(part, :quit)
        emit.reject(part, 'quit is valid only in an on_key handler') unless quit_allowed
        emit.reject(part, 'quit takes no arguments or block') unless arguments.call(part).empty? && !part.block
        emit.reject(part, 'quit must be a statement') unless parent.nil? || parent.is_a?(Prism::StatementsNode)
        replacements << [part.location.start_offset - node.location.start_offset,
                         part.location.end_offset - node.location.start_offset, "#{finished} = true", part]
      elsif widgets && (replacement = widget.call(part))
        emit.reject(part, "#{part.name} must be a statement") unless parent.nil? || parent.is_a?(Prism::StatementsNode)
        replacements << [part.location.start_offset - node.location.start_offset,
                         part.location.end_offset - node.location.start_offset, replacement, part]
      else
        part.compact_child_nodes.each { |child| visit.call(child, part) }
      end
    end
    visit.call(node, nil)
    original = node.slice.b
    text = +''.b
    line_nodes = [node]
    line_index = 0
    source_line = node.location.start_line
    candidates = []
    collect = lambda do |part|
      candidates << part if part.is_a?(Prism::CallNode) || part.is_a?(Prism::LocalVariableWriteNode) ||
        part.is_a?(Prism::IfNode) || part.is_a?(Prism::UnlessNode)
      part.compact_child_nodes.each { |child| collect.call(child) }
    end
    collect.call(node)
    line_origin = lambda do |number|
      candidates.find { |candidate| candidate.location.start_line == number } || node
    end
    cursor = 0
    append_original = lambda do |bytes|
      text << bytes
      bytes.count("\n").times do
        source_line += 1
        line_nodes << line_origin.call(source_line)
      end
    end
    replacements.sort_by(&:first).each do |start_at, end_at, replacement, origin|
      append_original.call(original.byteslice(cursor, start_at - cursor))
      line_nodes[-1] = origin
      text << replacement.b
      replacement.count("\n").times { line_nodes << origin }
      source_line += original.byteslice(start_at, end_at - start_at).count("\n")
      cursor = end_at
    end
    append_original.call(original.byteslice(cursor, original.bytesize - cursor))
    text.force_encoding(Encoding::UTF_8)
    text.lines.each_with_index do |line, index|
      emit.call(line_nodes.fetch(index, node), "#{indent}#{line.chomp}") unless line.strip.empty?
    end
  end

  render_text = lambda do |nodes, box_node, box_options|
    if nodes.length == 1 && declaration.call(nodes.first, :text_line)
      node = nodes.first
      emit.reject(node, 'text_line takes no block') if node.block
      parts, opts = options.call(node, [:align], 'text_line')
      emit.reject(node, 'text_line requires one Line expression') unless parts.length == 1
      alignment = opts.key?(:align) ? symbol.call(opts[:align], [:center], 'text_line align') : nil
      emit.call(node, "      #{paragraph} = #{ui}.paragraph_line(#{parts.first.slice})")
      emit.call(node, "      #{paragraph} = #{paragraph}.centered") if alignment == :center
      nodes = []
    end
    text_nodes = nodes.map do |node|
      emit.reject(node, 'box accepts only text declarations') unless declaration.call(node, :text) && !node.block
      parts, opts = options.call(node, %i[style align], 'text')
      emit.reject(node, 'text requires one content expression') unless parts.length == 1
      alignment = opts.key?(:align) ? symbol.call(opts[:align], [:center], 'text align') : nil
      color = if opts.key?(:style)
        style = opts[:style]
        if style.is_a?(Prism::NilNode)
          nil
        elsif style.is_a?(Prism::SymbolNode)
          { warning: :orange, success: :green, error: :red }.fetch(style.unescaped.to_sym) do
            emit.reject(style, 'supported named text styles are :warning, :success and :error')
          end
        elsif style.is_a?(Prism::HashNode) && style.elements.length == 1 &&
            style.elements.first.is_a?(Prism::AssocNode) &&
            style.elements.first.key.is_a?(Prism::SymbolNode) && style.elements.first.key.unescaped == 'fg'
          symbol.call(style.elements.first.value, %i[yellow red green orange], 'text style fg')
        else
          emit.reject(style, 'text style supports a named color style or { fg: :color }')
        end
      end
      [node, parts.first, alignment, color]
    end
    emit.reject(box_node || view, 'box requires one text or text_line declaration') if text_nodes.empty? && !nodes.empty?
    style = text_nodes.first&.drop(2)
    text_nodes.drop(1).each do |node, _content, align, color|
      emit.reject(node, 'text lines in one box require the same style and alignment') unless [align, color] == style
    end
    unless text_nodes.empty?
      text_nodes.each_with_index do |(node, content), index|
        expression = index.zero? ? content.slice : "#{ui}.join_lines(#{lines}, #{content.slice})"
        emit.call(node, "      #{lines} = #{expression}")
      end
      emit.call(text_nodes.first.first, "      #{paragraph} = #{ui}.paragraph(#{lines})")
      emit.call(text_nodes.first.first, "      #{paragraph} = #{paragraph}.centered") if style[0] == :center
      emit.call(text_nodes.first.first, "      #{paragraph} = #{paragraph}.#{style[1]}") if style[1]
    end
    if box_node
      border = box_options.key?(:border) ? symbol.call(box_options[:border], %i[plain rounded thick], 'box border') : :rounded
      block_expr = "#{ui}.bordered"
      block_expr += ".#{border}" unless border == :plain
      block_title = box_options.fetch(:title, nil)
      emit.reject(box_node, 'box title and title_line are mutually exclusive') if block_title && box_options.key?(:title_line)
      if box_options.key?(:title_line)
        block_expr += ".title_line(#{box_options.fetch(:title_line).slice})"
      else
        block_expr += ".title(#{block_title ? block_title.slice : title})" unless block_title.is_a?(Prism::NilNode)
      end
      emit.reject(box_node, 'box footer and footer_line are mutually exclusive') if
        box_options.key?(:footer) && box_options.key?(:footer_line)
      if box_options.key?(:footer)
        block_expr += ".title_bottom(#{box_options.fetch(:footer).slice})"
      end
      if box_options.key?(:footer_line)
        block_expr += ".title_bottom_line(#{box_options.fetch(:footer_line).slice})"
      end
      if box_options.key?(:title_align)
        alignment = symbol.call(box_options.fetch(:title_align), [:center], 'box title_align')
        block_expr += '.title_centered' if alignment == :center
      end
      emit.call(box_node, "      #{paragraph} = #{paragraph}.block(#{block_expr})")
    end
    width, height = box_options.values_at(:width, :height)
    emit.reject(box_node, 'box width and height must be specified together') if (!!width) != (!!height)
    area = width ? "#{ui}.centered_rect(#{width.slice}, #{height.slice}, #{frame}.area)" : "#{frame}.area"
    emit.call(text_nodes.last&.first || box_node || view, "      #{frame}.render(#{paragraph}, #{area})")
  end

  emit.call(app, "rust_import 'ratatui::UI', as: :#{ui}")
  emit.call(arguments.call(app).first, "#{title} = #{ui}.title_text(#{arguments.call(app).first.slice})")
  stderr = run_options[:stderr].is_a?(Prism::TrueNode)
  emit.call(app, "#{ui}.#{stderr ? 'run_stderr' : 'run'} do |#{terminal}|")
  emit.call(app, "  #{finished} = false")
  emit.call(app, "  until #{finished}")
  emit.call(view, "    #{terminal}.draw do |#{frame}|")
  view_nodes.each do |node|
    if declaration.call(node, :box)
      args, opts = options.call(node, %i[title title_line border footer footer_line title_align width height], 'box')
      emit.reject(node, 'box accepts only keyword options') unless args.empty?
      _names, content = block_body.call(node, 'box', 0)
      render_text.call(content, node, opts)
    elsif declaration.call(node, :text) || declaration.call(node, :text_line)
      render_text.call([node], nil, {})
    else
      source.call(node, '      ', false, true)
    end
  end
  emit.call(view, '    end')
  key_call = run_options.key?(:tick_ms) ? "poll_key(#{run_options.fetch(:tick_ms).slice})" : 'read_key'
  emit.call(app, "    #{event} = #{terminal}.#{key_call}")
  emit.call(app, "    if #{event} != 'resize' && #{event} != 'tick'")
  # Specific keys take precedence over catch-all handlers (including forms).
  keyed, fallback = [], []
  unconditional_keys = {}
  handlers.each do |handler, scope|
    form = declaration.call(handler, :edit_fields)
    keys, opts = options.call(handler, form ? nil : [:when], handler.name.to_s)
    condition = opts.delete(:when)
    guard = [scope, condition && "(#{condition.slice})"].compact.join(' && ')
    if form || keys.empty?
      emit.reject(handler, 'unguarded fallback shadows this handler') if fallback.any? { |entry| entry[1].empty? }
      emit.reject(handler, 'edit_fields accepts only keywords') if form && keys.any?
      fallback << [handler, guard, opts]
      next
    end
    tests = keys.map do |key|
      emit.reject(key, 'on_key requires string literal keys') unless key.is_a?(Prism::StringNode)
      emit.reject(key, 'unguarded on_key key shadows this handler') if unconditional_keys[key.unescaped]
      unconditional_keys[key.unescaped] = true if guard.empty?
      "#{event} == #{key.slice}"
    end
    predicate = "(#{tests.join(' || ')})"
    predicate += " && (#{guard})" unless guard.empty?
    keyed << [handler, predicate]
  end
  keyed.each_with_index do |(handler, predicate), index|
    emit.call(handler, "      #{index.zero? ? 'if' : 'elsif'} #{predicate}")
    block_body.call(handler, 'on_key', 0).last.each { |node| source.call(node, '        ', true) }
  end
  fallback.each_with_index do |(handler, guard, opts), index|
    branch = keyed.empty? && index.zero? ? 'if' : 'elsif'
    emit.call(handler, "      #{branch} #{guard.empty? ? 'true' : guard}")
    if declaration.call(handler, :on_key)
      names, nodes = block_body.call(handler, 'on_key fallback', 1)
      emit.call(handler, "        #{names.first} = #{event}")
      nodes.each { |node| source.call(node, '        ', true) }
      next
    end
    local_name = lambda do |node|
      emit.reject(node || handler, 'edit_fields requires symbols naming local variables') unless
        node.is_a?(Prism::SymbolNode) && node.unescaped.match?(/\A[a-z_][a-zA-Z0-9_]*\z/)
      node.unescaped
    end
    focus = local_name.call(opts.delete(:focus))
    fields = opts.map { |name, binding| [name.to_s, local_name.call(binding)] }
    emit.reject(handler, 'edit_fields requires at least one field') if fields.empty?
    bindings = [focus, *fields.map(&:last)]
    emit.reject(handler, 'edit_fields bindings must be distinct') unless bindings == bindings.uniq
    callbacks = {}
    block_body.call(handler, 'edit_fields', 0).last.each do |callback|
      emit.reject(callback, 'expected on_submit or on_cancel with no arguments') unless
        %i[on_submit on_cancel].any? { |name| declaration.call(callback, name) } && arguments.call(callback).empty?
      emit.reject(callback, "duplicate #{callback.name}") if callbacks.key?(callback.name)
      callbacks[callback.name] = block_body.call(callback, callback.name.to_s, 0).last
    end
    emit.reject(handler, 'edit_fields needs on_submit and on_cancel') unless callbacks.size == 2
    emit.call(handler, "        if #{event} == 'esc'")
    callbacks[:on_cancel].each { |node| source.call(node, '          ', true) }
    fields.each_with_index do |(name, buffer), i|
      emit.call(handler, "        elsif #{focus} == #{name.dump}")
      emit.call(handler, "          if #{event} == 'enter'")
      if i == fields.size - 1
        callbacks[:on_submit].each { |node| source.call(node, '            ', true) }
      else
        emit.call(handler, "            #{focus} = #{fields[i + 1].first.dump}")
      end
      emit.call(handler, "          elsif #{event} == 'tab'")
      emit.call(handler, "            #{focus} = #{fields[(i + 1) % fields.size].first.dump}")
      emit.call(handler, "          elsif #{event} == 'backspace'")
      emit.call(handler, "            #{buffer} = #{ui}.backspace_key(#{buffer})")
      emit.call(handler, "          elsif #{event}.length == 1")
      emit.call(handler, "            #{buffer} = #{ui}.append_key(#{buffer}, #{event})")
      emit.call(handler, '          end')
    end
    emit.call(handler, '        end')
  end
  emit.call(app, '      end') if handlers.any?
  emit.call(app, '    end')
  emit.call(app, '  end')
  emit.call(call, 'end')
  true
end
