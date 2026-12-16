# The shard boundary is deliberately small: one typed string argument and
# server-side record queries. No client expression can call the store.
module RustyRuby::Topcoat::Search
  private

  def fragment_parameter(node)
    options = keywords(args(node)[1], node)
    key, type = options.first
    unless options.size == 1 && type.is_a?(Prism::ConstantReadNode) && type.name == :String &&
        key.match?(/\A[a-z][a-z_0-9]*\z/) && key != :cx
      fail_at(node, "expected one String fragment parameter")
    end
    key
  end

  def keywords(hash, node)
    fail_at(node, "expected keyword arguments") unless hash.is_a?(Prism::KeywordHashNode)
    hash.elements.each_with_object({}) do |pair, result|
      unless pair.is_a?(Prism::AssocNode) && pair.key.is_a?(Prism::SymbolNode)
        fail_at(pair, "expected a keyword")
      end
      key = pair.key.unescaped.to_sym
      fail_at(pair, "duplicate keyword #{key}") if result.key?(key)
      value = pair.value
      result[key] = value.is_a?(Prism::ImplicitNode) ? value.value : value
    end
  end

  def fragment(name, node)
    @fragment_name = name
    @bulk_procedure = @delete_procedure = nil
    @parameter = @fragments.fetch(name)
    @mutating = @form = false
    view = render(body(node))
    <<~RUST
      #{@bulk_procedure}
      #{@delete_procedure}
      #[shard]
      async fn #{name}(cx: &Cx, #{@parameter}: String) -> Result<impl View> {
          #{mutation_signals}
          Ok(view! {
              #{"<p role=\"status\">$(feedback.get())</p>" if @mutating}
              #{view}
          })
      }
    RUST
  ensure
    @parameter = nil
  end

  def string_signal(node, value)
    unless value.is_a?(Prism::LocalVariableReadNode) && @signals[value.name].is_a?(Prism::StringNode)
      fail_at(node, "expected a String signal")
    end
    value.name
  end

  def fragment_call(node)
    key = @fragments.fetch(node.name)
    options = keywords(args(node).first, node)
    unless args(node).one? && !node.block && options.keys == [key]
      fail_at(node, "expected #{node.name}(#{key}: ...)")
    end
    signal = string_signal(node, options[key])
    "#{node.name}(#{key}: $(#{signal}.get()))"
  end

  def text_input(node)
    label, hash = args(node)
    options = keywords(hash, node)
    unless args(node).size == 2 && label.is_a?(Prism::StringNode) && !node.block &&
        (options.keys - %i[bind debounce]).empty?
      fail_at(node, "expected text_input with a label, bind: and optional debounce:")
    end
    signal = string_signal(node, options[:bind])
    delay = options[:debounce]
    if delay && !(delay.is_a?(Prism::IntegerNode) && (0..60_000).cover?(delay.value))
      fail_at(delay, "debounce must be 0..60000 milliseconds")
    end
    ms = delay ? delay.value : 0
    timer = ms.positive? ? %Q(data-debounce="#{ms}" ) : ""
    event = ms.positive? ? "settled" : "input"
    <<~RUST
      <label>#{literal(label)}
        <input type="search" #{timer}:value=$(#{signal}.get())
          @#{event}=$(|_input: Event| #{signal}.set(_input.target.value))>
      </label>
    RUST
  end

  def parameter?(node)
    call?(node) && node.name == @parameter && args(node).empty? && !node.block
  end

  def field?(node, *names)
    node.is_a?(Prism::CallNode) && names.include?(node.name) && node.receiver.is_a?(Prism::LocalVariableReadNode) &&
      node.receiver.name == @item && args(node).empty? && !node.block
  end
end
