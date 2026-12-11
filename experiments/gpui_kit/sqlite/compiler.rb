require_relative "../component"
require_relative "../expressions"
require_relative "../../../packages/rustyruby-seaorm/lib/rustyruby/seaorm/ruby_schema"
require_relative "../../../packages/rustyruby-seaorm/lib/rustyruby/seaorm/runtime"
require_relative "declarations"
require_relative "database_source"
require_relative "../desktop_defaults"

module GpuiSpike
  class DatabaseForm
    include Syntax
    include FormDeclarations
    include DatabaseSource
    include DesktopDefaults

    def initialize(compiler)
      @compiler = compiler
      @schema = RustyRuby::SeaORM::RubySchema.load(File.join(__dir__, 'schema.rb'))
      @table = @schema.tables.fetch(0)
      @records, @tabs, @saves = [], [], []
    end

    def compile(declarations)
      app = declarations.first
      fail_at(app, 'expected one desktop') unless declarations.one?
      title, quit = desktop_options(app)
      body(app).each { |node| declare(node) }
      validate(app)
      shared = File.read(File.join(__dir__, '../runtime.rs'))
      items = shared + @component.emit + RustyRuby::SeaORM::Runtime.new(@schema).source
      items += desktop_defaults
      items += database_source
      items += "type FormValues = Values_#{@component.name}; type FormView = View_#{@component.name};"
      items += "const RECORD_IDS: &[i64] = &[#{@records.map { |r| r[:id] }.join(',')}];"
      items += "const TAB_LABELS: &[&str] = &[#{@tabs.map { |t| quote(t[:label]) }.join(',')}];"
      items += "const SAVE_ORDER: &[usize] = &[#{@saves.join(',')}];"
      items += "const SUBMIT_LABEL: &str = #{quote(@submit_label)};"
      items += File.read(File.join(__dir__, 'worker.rs'))
      items += File.read(File.join(__dir__, 'workspace.rs'))
      startup = <<~RUST
        let path = std::env::args().nth(1).unwrap_or_else(|| "profiles.sqlite".into());
        gpui_kit::application().with_assets(gpui_kit::assets::Assets)
          .with_quit_mode(QuitMode::LastWindowClosed).run(move |cx| {
            gpui_kit::init(cx);
            install_desktop_defaults(cx, #{quote(title)}, #{quit});
            gpui_kit::open_window(WindowOptions {
              window_bounds: Some(WindowBounds::Windowed(Bounds::centered(None, size(px(760.), px(560.)), cx))),
              ..Default::default()
            }, cx, move |window, cx| {
              window.set_window_title(#{quote(title)});
              cx.new(|cx| ProfileForm::new(path, window, cx))
            }).detach_and_log_err(cx);
            cx.activate(true);
          });
      RUST
      [items, startup]
    end
  end
end
