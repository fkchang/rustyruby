module GpuiSpike
  module Views
    def render_nodes(nodes)
      nodes.map do |node|
        element = render_node(node)
        if call?(node, :text)
          _, value = Expressions.new(@compiler, @states, receiver: 'self.model').read(args(node).first)
          ".children((!(#{value}).is_empty()).then(|| #{element}))"
        else
          ".child(#{element})"
        end
      end.join("\n")
    end

    def render_node(node)
      fail_at(node, 'view expects component declarations') unless call?(node)
      case node.name
      when :row, :column
        options(node, 0, block: true)
        "div().flex().#{node.name == :row ? 'flex_row' : 'flex_col'}().gap_3()#{render_nodes(body(node))}"
      when :text
        args, opts = options(node, 1, ['tone'])
        type, expression = Expressions.new(@compiler, @states, receiver: 'self.model').read(args.first)
        fail_at(node, 'text expects string') unless type == :string
        fail_at(node, 'text tone must be :danger') if opts['tone'] && symbol(opts['tone']) != 'danger'
        "div()#{'.text_color(cx.theme().danger)' if opts['tone']}.child(#{expression})"
      when :input then input(node)
      when :checkbox then checkbox(node)
      when :button then button(node)
      when :table then table(node)
      else fail_at(node, "unsupported view component #{node.name}")
      end
    end

    def input(node)
      args, opts = options(node, 1, ['label'])
      name = symbol(args.first)
      state!(node, name, :string)
      fail_at(node, "input #{name} is already rendered in this component") if @inputs.key?(name)
      caption = opts['label'] ? string(opts['label']) : label(name)
      @inputs[name] = caption
      "div().flex().flex_col().gap_1().child(#{quote(caption)}).child(Input::new(&self.input_#{name}).id(#{quote(name)}).disabled(!self.editing))"
    end

    def checkbox(node)
      args, opts = options(node, 1, ['label'])
      name = symbol(args.first)
      state!(node, name, :bool)
      caption = opts['label'] ? string(opts['label']) : label(name)
      <<~RUST
        Checkbox::new(#{quote(name)}).label(#{quote(caption)}).checked(self.model.s_#{name}).disabled(!self.editing)
          .on_change(cx.listener(|this, checked, window, cx| {
            if !this.editing { return; }
            this.model.s_#{name} = *checked; this.changed(window, cx);
          }))
      RUST
    end

    def button(node)
      args, opts = options(node, 1, ['label'])
      name = symbol(args.first)
      fail_at(node, "unknown action #{name}") unless @actions.key?(name)
      caption = opts['label'] ? string(opts['label']) : label(name)
      <<~RUST
        Button::new(#{quote(name)}).label(#{quote(caption)}).disabled(!self.editing || !self.model.can_#{name}())
          .on_click(cx.listener(|this, _, window, cx| {
            if !this.editing { return; }
            this.model.action_#{name}(); this.changed(window, cx);
          }))
      RUST
    end

    def table(node)
      args, opts = options(node, 1, ['selection'])
      name = symbol(args.first)
      fail_at(node, "unknown resource #{name}") unless @resources.key?(name)
      fail_at(node, 'table requires selection: state') unless opts['selection']
      selected = symbol(opts['selection'])
      state!(node, selected, :string)
      fail_at(node, "table #{name} is already rendered in this component") if @selections.key?(name)
      @selections[name] = selected
      <<~RUST
        div().flex().flex_col().gap_2()
          .child(if self.resource_#{name}.loading { "Searching…" } else { "Select a result" })
          .child(Table::new().id(#{quote(name)}).accessibility_label(#{quote(label(name))})
            .child(TableBody::new().children(self.resource_#{name}.value.iter().map(|value| {
              let selected = self.model.s_#{selected} == *value;
              let key = value.clone();
              TableRow::new().id(SharedString::from(value.clone())).child(TableCell::new().child(
                Button::new("select").label(value.clone()).selected(selected)
                  .on_click(cx.listener(move |this, _, window, cx| {
                    this.model.s_#{selected} = key.clone(); this.changed(window, cx);
                  }))
              ))
            }))))
      RUST
    end
  end
end
