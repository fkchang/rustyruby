require "rustyruby/desktop"
require 'digest'
require_relative "parser"
require_relative "database_generator"
require "rustyruby/commands"

module RustyRuby::Desktop
  Compilation = Struct.new(:program, :title, :schema, :definitions, keyword_init: true)
  DEPENDENCIES = {
    'sea-orm' => {version: '=2.0.4', default_features: false, features: %w[sqlx-sqlite runtime-tokio macros]},
    'tokio' => {version: '=1.54.1', features: %w[macros rt]},
    'async-channel' => '=2.5.0'
  }.freeze

  def self.load_schema(path)
    require "rustyruby/seaorm/ruby_schema"
    require "rustyruby/seaorm/runtime"
    RustyRuby::SeaORM::RubySchema.load(path)
  rescue LoadError => error
    raise unless error.path == "rustyruby/seaorm/ruby_schema"
    raise ArgumentError, "Database editors need rustyruby-seaorm. Add it to your Gemfile and run bundle install."
  end

  def self.compile(path, schema_path: File.join(File.dirname(path), 'schema.rb'))
    schema = load_schema(schema_path)
    registry = RustyRuby::Conversions.new
    parsed = nil
    registry.program_entry :desktop, dependencies: DEPENDENCIES do |nodes, compiler|
      parsed = Parser.new(compiler, schema, component_root: File.dirname(File.expand_path(path))).parse(nodes)
      Generator.new(parsed, schema, File.basename(File.dirname(File.expand_path(path))) + '.sqlite').emit
    end
    program = RustyRuby::Program.new(path, conversions: registry).compile
    Compilation.new(program: program, title: parsed.title, schema: schema, definitions: parsed.editors)
  end

  class Generator
    include Syntax
    def initialize(parsed, schema, data_file)
      @parsed, @schema, @data_file = parsed, schema, data_file
    end

    def emit
      items = "const APP_TITLE: &str = #{quote(@parsed.title)};\n" + metadata
      slug = @parsed.app_name.downcase.gsub(/[^a-z0-9]+/, '-').sub(/^-/, '').sub(/-$/, '')
      items += "const APP_DATA_KEY: &str = #{quote(slug + '-' + Digest::SHA256.hexdigest(@parsed.app_name)[0, 8])};\n"
      items += "const SCHEMA_DDL: &[&str] = &[#{RustyRuby::SeaORM::Runtime.new(@schema).ddl.map { |sql| quote(sql) }.join(',')}];\n"
      items += RustyRuby::SeaORM::Runtime.new(@schema).source
      items += DatabaseGenerator.new(@parsed.editors).emit
      items += @parsed.components.emit
      items += action_metadata
      items += presentation_metadata
      items += "const FEEDBACK_COMPONENT: &str = #{quote(@parsed.feedback)};\n"
      items += "const IMPORT_SPEC: Option<ImportSpec> = #{@parsed.import ? "Some(ImportSpec { model: #{quote(@parsed.import[:model])}, progress: #{quote(@parsed.import[:progress])}, spinner: #{quote(@parsed.import[:spinner])}, review_dialog: #{@parsed.import[:review_dialog]}, dialog: #{quote(@parsed.import[:dialog])} })" : 'None'};\n"
      items += "mod text_keymap {\n#{File.read(File.join(__dir__, 'text_keymap.rs'))}\n}\n"
      %w[values bootstrap component_api controls view record_table record_list worker manager lifecycle actions presentation report render import_ui import_review].each { |file| items += File.read(File.join(__dir__, "#{file}.rs")) }
      items += File.read(File.join(__dir__, @parsed.import ? 'csv_import.rs' : 'no_import.rs'))
      startup = <<~RUST
        let launch = match launch_options() { Ok(options) => options, Err(message) => { eprintln!("{message}"); std::process::exit(2); } };
        if launch.initialize_only {
          let runtime = tokio::runtime::Builder::new_current_thread().enable_all().build().expect("database runtime");
          let result = runtime.block_on(async { let store = open_store(&launch.path).await?; store.close().await.map_err(DbError::from) });
          if let Err(error) = result { eprintln!("{}", error.message); std::process::exit(1); }
          println!("Database ready: {}", launch.path); return;
        }
        let path = launch.path;
        gpui_kit::application().with_assets(gpui_kit::assets::Assets).with_quit_mode(QuitMode::Explicit).run(move |cx| {
          gpui_kit::init(cx); configure_editor(cx);
          gpui_kit::open_window(WindowOptions {
            window_min_size: Some(size(px(if EDITORS.iter().any(|editor| editor.columns.len() > 4) { 1000. } else { 800. }), px(560.))),
            window_bounds: Some(WindowBounds::Windowed(Bounds::centered(None, size(px(1200.), px(800.)), cx))),
            ..Default::default()
          }, cx, move |window, cx| {
            window.set_window_title(APP_TITLE);
            cx.new(|cx| EditorApp::new(path, window, cx))
          }).detach_and_log_err(cx);
          cx.activate(true);
        });
      RUST
      [items, startup]
    end

    def metadata
      definitions = @parsed.editors.map do |editor|
        fields = editor.fields.map do |field|
          kind = if field.component then "FieldKind::Custom(#{quote(field.component)})"
            elsif field.target then "FieldKind::Reference(#{quote(field.target)})"
            else "FieldKind::#{field.kind}" end
          bounds = [field.min, field.max].map { |value| value.nil? ? 'None' : "Some(#{value})" }
          "FieldSpec { key: #{quote(field.column.name)}, label: #{quote(field.label)}, kind: #{kind}, language: #{quote(field.language.to_s)}, emacs: #{field.keymap == 'emacs'}, required: #{field.required}, email: #{field.email}, min: #{bounds.first}, max: #{bounds.last}, options: &[#{field.options.map { |v| quote(v) }.join(',')}], searchable: #{field.searchable}, tooltip: #{quote(field.tooltip)}, tooltip_component: #{quote(field.tooltip_component)} }"
        end
        styles = editor.column_styles.map do |key, style|
          tones = style[:tones].map { |value, tone| "(#{quote(value)}, Tone::#{tone.capitalize})" }.join(',')
          "ColumnStyle { key: #{quote(key)}, component: #{quote(style[:component])}, tones: &[#{tones}] }"
        end
        details = editor.details ? "Some(#{quote(editor.details)})" : 'None'
        sections = editor.sections.map do |section|
          "FormSection { title: #{quote(section.title)}, fields: #{field_keys(section.fields)} }"
        end
        search_label = editor.search_label ? "Some(#{quote(editor.search_label)})" : 'None'
        search_fields = editor.search_fields ? "Some(#{field_keys(editor.search_fields)})" : 'None'
        crud = %w[create update delete].map { |action| "#{action}: #{editor.crud.include?(action)}" }.join(', ')
        "EditorSpec { model: #{quote(editor.table.model_name)}, table: #{quote(editor.table.name)}, singular: #{quote(label(editor.name))}, plural: #{quote(label(editor.table.name))}, title: #{quote(editor.title)}, fields: &[#{fields.join(',')}], columns: #{field_keys(editor.columns)}, column_styles: &[#{styles.join(',')}], details: #{details}, crud: Crud { #{crud} }, sections: &[#{sections.join(',')}], search_label: #{search_label}, search_fields: #{search_fields}, report: #{report_metadata(editor.report)} }"
      end
      "static EDITORS: &[EditorSpec] = &[#{definitions.join(',')}];\n"
    end

    def field_keys(keys) = "&[#{keys.map { |key| quote(key) }.join(',')}]"

    def report_metadata(report)
      return 'None' unless report
      "Some(ReportSpec { title: #{quote(report.title)}, component: #{quote(report.component)}, group_label: #{quote(report.group_label)}, filter_label: #{quote(report.filter_label)} })"
    end

    def action_metadata
      declarations = @parsed.action_declarations
      optional_string = ->(value) { value ? "Some(#{quote(value)})" : 'None' }
      action_list = ->(ids) { "&[#{ids.map { |id| quote(id) }.join(',')}]" }
      actions = declarations.actions.values.map do |action|
        handler = "ActionHandler::#{action.handler.split('_').map(&:capitalize).join}"
        handler += "(#{optional_string.call(action.editor)})" if action.handler == 'new_record'
        predicate = action.predicate ? "Some(ActionPredicate::#{action.predicate.capitalize})" : 'None'
        "ActionSpec { id: #{quote(action.id)}, label: #{quote(action.label)}, shortcut: #{optional_string.call(action.shortcut)}, handler: #{handler}, predicate: #{predicate} }"
      end
      menus = declarations.menus.map do |menu|
        "ActionMenuSpec { label: #{quote(menu.label)}, component: #{quote(menu.component)}, actions: #{action_list.call(menu.actions)} }"
      end
      context_menus = @parsed.editors.filter_map do |editor|
        menu = declarations.context_menus[editor.name]
        next unless menu
        "ContextMenuSpec { model: #{quote(editor.table.model_name)}, component: #{quote(menu.component)}, actions: #{action_list.call(menu.actions)} }"
      end
      palette = declarations.palette
      palette_spec = palette ? "Some(PaletteSpec { shortcut: #{quote(palette.shortcut)}, component: #{quote(palette.component)} })" : 'None'
      <<~RUST
        static DESKTOP_ACTIONS: &[ActionSpec] = &[#{actions.join(',')}];
        static ACTION_MENUS: &[ActionMenuSpec] = &[#{menus.join(',')}];
        static CONTEXT_MENUS: &[ContextMenuSpec] = &[#{context_menus.join(',')}];
        static PALETTE_SPEC: Option<PaletteSpec> = #{palette_spec};
      RUST
    end

    def presentation_metadata
      declarations = @parsed.presentations
      optional_string = ->(value) { value ? "Some(#{quote(value)})" : 'None' }
      states = declarations.empty_states.values.map do |empty|
        editor = @parsed.editors.find { |candidate| candidate.name == empty.editor }
        state = "EmptyKind::#{empty.state.split('_').map(&:capitalize).join}"
        "EmptyOverride { model: #{quote(editor.table.model_name)}, state: #{state}, component: #{quote(empty.component)}, " \
          "title: #{optional_string.call(empty.title)}, description: #{optional_string.call(empty.description)}, action: #{optional_string.call(empty.action)}, icon: #{icon_metadata(empty.icon)} }"
      end
      lists = @parsed.editors.filter_map do |editor|
        list = declarations.virtual_lists[editor.name]
        next unless list
        "VirtualListSpec { model: #{quote(editor.table.model_name)}, field: #{quote(list.field)}, component: #{quote(list.component)}, icon: #{icon_metadata(list.icon)} }"
      end
      <<~RUST
        static EMPTY_OVERRIDES: &[EmptyOverride] = &[#{states.join(',')}];
        static VIRTUAL_LISTS: &[VirtualListSpec] = &[#{lists.join(',')}];
        const RESIZABLE_COMPONENT: Option<&str> = #{optional_string.call(declarations.panel_layout&.component)};
      RUST
    end

    def icon_metadata(icon)
      return 'None' unless icon
      "Some(IconSpec { component: #{quote(icon[:component])}, name: #{quote(icon[:name])} })"
    end
  end
end
