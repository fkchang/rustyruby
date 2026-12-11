require_relative "expressions"
require_relative "component"
require_relative "desktop_defaults"

module GpuiSpike
  class Compiler
    include Syntax
    include DesktopDefaults

    def initialize(compiler)
      @compiler = compiler
    end

    def compile(declarations)
      app = declarations.first
      fail_at(app, 'expected one desktop') unless declarations.one?
      title, quit = desktop_options(app)
      components, tabs = {}, []
      body(app).each do |node|
        fail_at(node, 'desktop expects component or tab') unless call?(node)
        case node.name
        when :component
          args, = options(node, 1, block: true)
          name = symbol(args.first)
          fail_at(node, "duplicate component #{name}") if components.key?(name)
          components[name] = Component.new(@compiler, name, body(node))
        when :tab
          args, = options(node, 2)
          tabs << [string(args.first), symbol(args.last), node]
        else fail_at(node, 'desktop expects component or tab')
        end
      end
      fail_at(app, 'desktop requires tabs') if tabs.empty?
      tabs.each { |_, name, node| fail_at(node, "unknown component #{name}") unless components.key?(name) }
      items = File.read(File.join(__dir__, 'runtime.rs'))
      items += desktop_defaults
      items += components.values.map(&:emit).join("\n")
      items += workspace(tabs)
      items += "fn bind_shortcuts(cx: &mut App) { cx.bind_keys([#{components.values.flat_map(&:key_bindings).join(', ')}]); }"
      startup = <<~RUST
        gpui_kit::application().with_assets(gpui_kit::assets::Assets)
          .with_quit_mode(QuitMode::LastWindowClosed).run(|cx| {
            gpui_kit::init(cx);
            install_desktop_defaults(cx, #{quote(title)}, #{quit});
            bind_shortcuts(cx);
            gpui_kit::open_window(WindowOptions {
              window_bounds: Some(WindowBounds::Windowed(Bounds::centered(None, size(px(760.), px(560.)), cx))),
              ..Default::default()
            }, cx, |window, cx| {
              window.set_window_title(#{quote(title)});
              cx.new(|cx| Workspace::new(window, cx))
            }).detach_and_log_err(cx);
            cx.activate(true);
          });
      RUST
      [items, startup]
    end

    private

    def workspace(tabs)
      fields = tabs.each_index.map { |i| "tab_#{i}: Option<Entity<View_#{tabs[i][1]}>>, " }.join
      initial = tabs.each_index.map { |i| "tab_#{i}: Some(cx.new(|cx| View_#{tabs[i][1]}::new(window, cx)))," }.join
      controls = tabs.each_with_index.map do |(title, _, _), i|
        ".child(Tab::new().label(#{quote(title)}))"
      end.join
      branches = tabs.each_index.map do |i|
        "#{i} => self.tab_#{i}.as_ref().map(|v| v.clone().into_any_element()),"
      end.join
      <<~RUST
        struct Workspace { active: usize, #{fields} }
        impl Workspace {
          fn new(window: &mut Window, cx: &mut Context<Self>) -> Self { Self { active: 0, #{initial} } }
        }
        impl Render for Workspace {
          fn render(&mut self, _window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
            let content = match self.active { #{branches} _ => None };
            div().size_full().flex().flex_col().gap_4().p_6().bg(cx.theme().background).text_color(cx.theme().foreground)
              .child(TabBar::new("tabs").selected_index(self.active)#{controls}
                .on_click(cx.listener(|this, index, _, cx| { this.active = *index; cx.notify(); })))
              .child(content.unwrap_or_else(|| div().child("This tab is closed").into_any_element()))
          }
        }
      RUST
    end
  end
end
