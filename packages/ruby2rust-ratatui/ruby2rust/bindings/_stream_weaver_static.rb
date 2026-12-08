# Static StreamWeaverCharm screens, lowered through the typed Ratatui surface.
# The supported shape is tui(title) { [box(title:, border:) {] text(...) [}] }.run!(seconds: n).

lambda do |call, emit|
  app = call.receiver
  # Other objects can have run! methods; leave those to the ordinary compiler.
  next false unless app.is_a?(Prism::CallNode) && app.receiver.nil? && app.name == :tui
  emit.reject(call, 'safe navigation is unsupported for native run!') if call.safe_navigation?
  emit.reject(app, 'safe navigation is unsupported for tui') if app.safe_navigation?

  arguments = ->(node) { node.arguments&.arguments || [] }
  options = lambda do |node, permitted, label|
    parts = arguments.call(node).dup
    keywords = parts.last.is_a?(Prism::KeywordHashNode) ? parts.pop : nil
    values = {}
    keywords&.elements&.each do |pair|
      unless pair.is_a?(Prism::AssocNode) && pair.key.is_a?(Prism::SymbolNode)
        emit.reject(pair, "#{label} requires literal keyword names")
      end
      key = pair.key.unescaped.to_sym
      emit.reject(pair.key, "unsupported #{label} option #{key}") unless permitted.include?(key)
      emit.reject(pair.key, "duplicate #{label} option #{key}") if values.key?(key)
      values[key] = pair.value
    end
    [parts, values]
  end
  statements = lambda do |node, label|
    block = node.block
    emit.reject(node, "#{label} requires a block") unless block.is_a?(Prism::BlockNode)
    emit.reject(block, "#{label} does not take block parameters") if block.parameters
    emit.reject(block, "#{label} requires statements") unless block.body.is_a?(Prism::StatementsNode)
    block.body.body
  end
  symbol = lambda do |node, allowed, label|
    emit.reject(node, "#{label} must be one of #{allowed.map { |item| ":#{item}" }.join(', ')}") unless
      node.is_a?(Prism::SymbolNode) && allowed.include?(node.unescaped.to_sym)
    node.unescaped.to_sym
  end

  run_args, run_options = options.call(call, [:seconds], 'run!')
  emit.reject(call, 'run! accepts only seconds: for a static native screen') unless run_args.empty?
  seconds = run_options[:seconds]
  emit.reject(call, 'native run! requires seconds: to hold the screen') unless seconds
  emit.reject(call, 'run! does not take a block') if call.block

  app_args, app_options = options.call(app, [], 'tui')
  emit.reject(app, 'tui requires one title expression') unless app_args.length == 1 && app_options.empty?
  app_title = app_args.first
  box_title = nil
  content = statements.call(app, 'tui')
  box = nil
  if content.length == 1 && content.first.is_a?(Prism::CallNode) && content.first.name == :box && content.first.receiver.nil?
    box = content.first
    box_args, box_options = options.call(box, [:title, :border], 'box')
    emit.reject(box, 'box takes only title: and border:') unless box_args.empty?
    border = box_options.key?(:border) ? symbol.call(box_options[:border], %i[plain rounded], 'box border') : :rounded
    box_title = box_options[:title] if box_options.key?(:title)
    content = statements.call(box, 'box')
  else
    border = :plain
  end
  emit.reject(box || app, 'static tui requires at least one text') if content.empty?

  texts = content.filter_map do |node|
    next if node.is_a?(Prism::LocalVariableWriteNode)
    unless node.is_a?(Prism::CallNode) && node.receiver.nil? && node.name == :text && !node.block
      emit.reject(node, 'static tui supports text declarations in one optional box')
    end
    parts, opts = options.call(node, %i[style align], 'text')
    emit.reject(node, 'text requires one content expression') unless parts.length == 1
    align = opts.key?(:align) ? symbol.call(opts[:align], [:center], 'text align') : nil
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
    [node, parts.first, align, color]
  end
  emit.reject(box || app, 'static tui requires at least one text') if texts.empty?
  first_style = texts.first.drop(2)
  texts.drop(1).each do |node, _value, align, color|
    emit.reject(node, 'all text lines in one panel must use the same style and alignment') unless [align, color] == first_style
  end

  alias_name = emit.fresh_constant('UI')
  terminal = emit.fresh_name('terminal')
  frame = emit.fresh_name('frame')
  title_name = emit.fresh_name('title')
  lines = emit.fresh_name('text_lines')
  paragraph = emit.fresh_name('paragraph')
  emit.call(app, "rust_import 'ratatui::UI', as: :#{alias_name}")
  if box_title
    app_title_name = emit.fresh_name('app_title')
    emit.call(app_title, "#{app_title_name} = #{alias_name}.title_text(#{app_title.slice})")
  else
    emit.call(app_title, "#{title_name} = #{alias_name}.title_text(#{app_title.slice})")
  end
  if box_title && !box_title.is_a?(Prism::NilNode)
    emit.call(box_title, "#{title_name} = #{alias_name}.title_text(#{box_title.slice})")
  end
  emit.call(app, "#{alias_name}.run do |#{terminal}|")
  emit.call(app, "  #{terminal}.draw do |#{frame}|")
  index = 0
  content.each do |node|
    if node.is_a?(Prism::LocalVariableWriteNode)
      emit.call(node, "    #{node.slice}")
      next
    end
    value = texts.fetch(index)[1]
    if index.zero?
      emit.call(node, "    #{lines} = #{value.slice}")
    else
      emit.call(node, "    #{lines} = #{alias_name}.join_lines(#{lines}, #{value.slice})")
    end
    index += 1
  end
  emit.call(texts.first.first, "    #{paragraph} = #{alias_name}.paragraph(#{lines})")
  emit.call(texts.first.first, "    #{paragraph} = #{paragraph}.centered") if first_style[0] == :center
  emit.call(texts.first.first, "    #{paragraph} = #{paragraph}.#{first_style[1]}") if first_style[1]
  block = "#{alias_name}.bordered"
  block += '.rounded' if border == :rounded
  block += ".title(#{title_name})" unless box_title.is_a?(Prism::NilNode)
  emit.call(box || app, "    #{paragraph} = #{paragraph}.block(#{block})")
  emit.call(texts.last.first, "    #{frame}.render(#{paragraph}, #{frame}.area)")
  emit.call(app, '  end')
  emit.call(call, "  #{alias_name}.pause(#{seconds.slice})")
  emit.call(call, 'end')
  true
end
