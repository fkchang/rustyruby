require_relative "expressions"
require_relative "views"
require_relative "resources"

module GpuiSpike
  class Component
    include Syntax
    include Views
    include Resources

    def initialize(compiler, name, nodes)
      @compiler, @name = compiler, name
      @states, @actions, @resources, @inputs, @selections = {}, {}, {}, {}, {}
      @exposed = []
      @view = nil
      nodes.each { |node| declare(node) }
      fail_at(nodes.first, 'component requires view') unless @view
      @expressions = Expressions.new(compiler, @states)
      @exposed.each { |field| fail_at(nodes.first, "unknown exposed state #{field}") unless @states.key?(field) }
    end

    attr_reader :name, :states, :exposed

    def emit
      view = render_nodes(body(@view))
      model_fields = @states.map { |name, (type, _)| "s_#{name}: #{rust_type(type)}," }.join
      initial = @states.map { |name, (_, node)| "s_#{name}: #{@expressions.read(node).last}," }.join
      action_methods = @actions.map { |name, node| action(name, node) }.join
      <<~RUST
        gpui_kit::actions!(intentions, [#{@actions.keys.map { |name| "Command_#{@name}_#{name}" }.join(', ')}]);
        #{value_type}
        #[derive(Clone)]
        struct Model_#{@name} { #{model_fields} }
        impl Model_#{@name} {
          fn new() -> Self { Self { #{initial} } }
          #{action_methods}
        }
        struct View_#{@name} {
          model: Model_#{@name},
          _subscriptions: Vec<Subscription>,
          focus: FocusHandle,
          editing: bool,
          #{@inputs.keys.map { |name| "input_#{name}: Entity<InputState>," }.join}
          #{resource_fields}
        }
        impl View_#{@name} {
          fn new(window: &mut Window, cx: &mut Context<Self>) -> Self {
            let model = Model_#{@name}::new();
            let mut subscriptions = Vec::new();
            #{input_setup}
            let mut this = Self { model, _subscriptions: subscriptions, focus: cx.focus_handle(), editing: true,
              #{@inputs.keys.map { |name| "input_#{name}," }.join}
              #{resource_initializers}
            };
            this.refresh(cx);
            this
          }
          fn changed(&mut self, window: &mut Window, cx: &mut Context<Self>) {
            #{input_sync}
            self.refresh(cx);
            cx.notify();
          }
          fn refresh(&mut self, cx: &mut Context<Self>) { #{resource_refresh} }
          #{value_methods}
        }
        impl Render for View_#{@name} {
          fn render(&mut self, _window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
            div().id("component").key_context(#{quote(@name)}).track_focus(&self.focus)
              .w_full().flex().flex_col().gap_3()#{action_listeners}#{view}
          }
        }
      RUST
    end

    def key_bindings
      @actions.filter_map do |name, node|
        _, opts = options(node, 1, ['enabled', 'shortcut'], block: true)
        key = if opts['shortcut']
          quote(string(opts['shortcut']))
        elsif name == 'save'
          'if cfg!(target_os = "macos") { "cmd-s" } else { "ctrl-s" }'
        end
        "KeyBinding::new(#{key}, Command_#{@name}_#{name}, Some(#{quote(@name)}))" if key
      end
    end

    private

    def declare(node)
      fail_at(node, 'expected state, action, resource or view') unless call?(node)
      case node.name
      when :expose
        fail_at(node, 'expose expects state names') if args(node).empty? || node.block
        args(node).each do |arg|
          field = symbol(arg)
          fail_at(node, "duplicate exposed state #{field}") if @exposed.include?(field)
          @exposed << field
        end
      when :state
        args, = options(node, 2)
        name = symbol(args.first)
        reserve(node, name)
        type, = Expressions.new(@compiler, {}).read(args.last)
        @states[name] = [type, args.last]
      when :action, :resource
        args, = options(node, 1, node.name == :action ? ['enabled', 'shortcut'] : ['watch'], block: true)
        name = symbol(args.first)
        reserve(node, name)
        (node.name == :action ? @actions : @resources)[name] = node
      when :view
        options(node, 0, block: true)
        fail_at(node, 'duplicate view') if @view
        @view = node
      else fail_at(node, "unsupported declaration #{node.name}")
      end
    end

    def value_type
      return '' if @exposed.empty?
      fields = @exposed.map { |name| "#{name}: #{rust_type(@states.fetch(name).first)}," }.join
      "#[derive(Clone, Debug, PartialEq, Eq)] struct Values_#{@name} { #{fields} }"
    end

    def value_methods
      return '' if @exposed.empty?
      read = @exposed.map { |name| "#{name}: self.model.s_#{name}.clone()," }.join
      write = @exposed.map { |name| "self.model.s_#{name} = values.#{name}.clone();" }.join
      <<~RUST
        fn values(&self) -> Values_#{@name} { Values_#{@name} { #{read} } }
        fn load_values(&mut self, values: &Values_#{@name}, window: &mut Window, cx: &mut Context<Self>) {
          #{write} self.changed(window, cx);
        }
      RUST
    end

    def reserve(node, name)
      fail_at(node, "duplicate declaration #{name}") if [@states, @actions, @resources].any? { |h| h.key?(name) }
    end

    def rust_type(type) = {string: 'String', bool: 'bool'}.fetch(type)

    def state!(node, name, type)
      fail_at(node, "#{name} must be #{type} state") unless @states[name]&.first == type
    end

    def action(name, node)
      _, opts = options(node, 1, ['enabled', 'shortcut'], block: true)
      condition = @expressions.predicate(opts['enabled'])
      statements = body(node).map { |line| @expressions.assignment(line) }.join("\n")
      <<~RUST
        fn can_#{name}(&self) -> bool { #{condition} }
        fn action_#{name}(&mut self) -> bool {
          if !self.can_#{name}() { return false; }
          #{statements}
          true
        }
      RUST
    end

    def action_listeners
      @actions.keys.map do |name|
        <<~RUST
          .on_action(cx.listener(|this, _: &Command_#{@name}_#{name}, window, cx| {
            if !this.editing { return; }
            this.model.action_#{name}(); this.changed(window, cx);
          }))
        RUST
      end.join
    end

    def input_setup
      @inputs.map do |name, caption|
        <<~RUST
          let input_#{name} = cx.new(|cx| {
            let mut input = InputState::new(window, cx).placeholder(#{quote(caption)});
            input.set_value(model.s_#{name}.clone(), window, cx);
            input
          });
          subscriptions.push(cx.subscribe_in(&input_#{name}, window, |this, input, event, window, cx| {
            if matches!(event, InputEvent::Change) {
              if !this.editing { return; }
              this.model.s_#{name} = input.read(cx).value().to_string();
              this.changed(window, cx);
            }
          }));
        RUST
      end.join
    end

    def input_sync
      @inputs.keys.map do |name|
        <<~RUST
          if self.input_#{name}.read(cx).value().as_ref() != self.model.s_#{name}.as_str() {
            let value = self.model.s_#{name}.clone();
            self.input_#{name}.update(cx, |input, cx| input.set_value(value, window, cx));
          }
        RUST
      end.join
    end
  end
end
