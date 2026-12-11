require "rustyruby/desktop"
require 'digest'
require_relative "parser"
require_relative "database_generator"
require "rustyruby/commands"
require "rustyruby/seaorm/ruby_schema"
require "rustyruby/seaorm/runtime"

module RustyRuby::Desktop
  Compilation = Struct.new(:program, :title, :schema, :definitions, keyword_init: true)
  DEPENDENCIES = {
    'gpui-kit' => '=0.13.0',
    'sea-orm' => {version: '=2.0.4', default_features: false, features: %w[sqlx-sqlite runtime-tokio macros]},
    'tokio' => {version: '=1.54.1', features: %w[macros rt]},
    'async-channel' => '=2.5.0'
  }.freeze

  def self.compile(path, schema_path: File.join(File.dirname(path), 'schema.rb'))
    schema = RustyRuby::SeaORM::RubySchema.load(schema_path)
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
      slug = @parsed.title.downcase.gsub(/[^a-z0-9]+/, '-').sub(/^-/, '').sub(/-$/, '')
      items += "const APP_DATA_KEY: &str = #{quote(slug + '-' + Digest::SHA256.hexdigest(@parsed.title)[0, 8])};\n"
      items += "const SCHEMA_DDL: &[&str] = &[#{RustyRuby::SeaORM::Runtime.new(@schema).ddl.map { |sql| quote(sql) }.join(',')}];\n"
      items += RustyRuby::SeaORM::Runtime.new(@schema).source
      items += DatabaseGenerator.new(@parsed.editors).emit
      items += @parsed.components.emit
      items += "const IMPORT_SPEC: Option<ImportSpec> = #{@parsed.import ? "Some(ImportSpec { model: #{quote(@parsed.import[:model])}, progress: #{quote(@parsed.import[:progress])}, spinner: #{quote(@parsed.import[:spinner])} })" : 'None'};\n"
      %w[values bootstrap component_api controls view record_table worker manager lifecycle render import_ui].each { |file| items += File.read(File.join(__dir__, "#{file}.rs")) }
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
          "FieldSpec { key: #{quote(field.column.name)}, label: #{quote(field.label)}, kind: #{kind}, required: #{field.required}, email: #{field.email}, min: #{bounds.first}, max: #{bounds.last}, options: &[#{field.options.map { |v| quote(v) }.join(',')}], searchable: #{field.searchable} }"
        end
        "EditorSpec { model: #{quote(editor.table.model_name)}, table: #{quote(editor.table.name)}, singular: #{quote(label(editor.name))}, plural: #{quote(label(editor.table.name))}, title: #{quote(editor.title)}, fields: &[#{fields.join(',')}], columns: &[#{editor.columns.map { |name| quote(name) }.join(',')}] }"
      end
      "static EDITORS: &[EditorSpec] = &[#{definitions.join(',')}];\n"
    end
  end
end
