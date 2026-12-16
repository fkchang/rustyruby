require 'rustyruby/desktop'
require 'rustyruby/contribution_bundle'

module RustyRuby::Desktop
  class Components
    KINDS = %w[field activity display decorator dialog menu command_palette empty resizable virtual_list icon record_details].freeze
    attr_reader :used

    def initialize(root)
      @root = root
      @local, @used = {}, {}
    end

    def import(name, path)
      raise ArgumentError, "duplicate local component #{name}" if @local.key?(name)
      bundle = load_bundle(File.expand_path(path, @root))
      raise ArgumentError, 'component name differs from manifest' unless bundle.name == name
      @local[name] = bundle
    end

    def fetch(name, kind:)
      path = File.join(__dir__, 'components', name)
      bundle = @local[name] || (load_bundle(path) if File.directory?(path))
      raise ArgumentError, "unknown #{kind} component #{name}" unless bundle
      raise ArgumentError, "#{name} is not a #{kind} component" unless bundle.manifest['component_kind'] == kind
      @used[name] = bundle
      bundle
    end

    def load_bundle(path)
      bundle = RustyRuby::ContributionBundle.new(path)
      manifest = bundle.manifest
      raise ArgumentError, 'expected a gpui-kit-component bundle' unless bundle.kind == 'gpui-kit-component'
      raise ArgumentError, "component_kind must be one of #{KINDS.join(', ')}" unless KINDS.include?(manifest['component_kind'])
      if manifest['component_kind'] == 'field'
        raise ArgumentError, 'field components currently bind string values' unless manifest['schema_type'] == 'string'
      end
      features = manifest.fetch('gpui_features', [])
      raise ArgumentError, 'gpui_features must list Cargo feature names' unless features.is_a?(Array) && features.all? { |feature| feature.is_a?(String) && feature.match?(/\A[a-zA-Z_][a-zA-Z_0-9-]*\z/) }
      if manifest.key?('languages')
        languages = manifest['languages']
        raise ArgumentError, 'languages must list supported names on a field component' unless manifest['component_kind'] == 'field' && languages.is_a?(Array) && !languages.empty? && languages.all? { |language| language.is_a?(String) && language.match?(/\A[a-z][a-z0-9_]*\z/) }
      end
      if manifest['component_kind'] == 'icon'
        icons = manifest['icons']
        raise ArgumentError, 'icons must list supported names' unless icons.is_a?(Array) && !icons.empty? && icons.all? { |name| name.is_a?(String) && name.match?(/\A[a-z][a-z0-9_]*\z/) }
      end
      %w[record_conditions record_report].each do |key|
        if manifest.key?(key) && !(manifest['component_kind'] == 'record_details' && manifest[key] == true)
          raise ArgumentError, "#{key} must be true on a record_details component"
        end
      end
      raise ArgumentError, 'component requires component.rs and test.rs' unless %w[component.rs test.rs].all? { |file| manifest['files'].include?(file) }
      deps = manifest.fetch('dependencies', {})
      raise ArgumentError, 'dependencies must map crate names to version strings' unless deps.is_a?(Hash) && deps.all? { |key, value| key.match?(/\A[a-zA-Z_][a-zA-Z0-9_-]*\z/) && value.is_a?(String) && !value.empty? }
      bundle
    end

    def emit
      @used.values.map do |bundle|
        imports = case bundle.manifest['component_kind']
        when 'field' then 'use super::validate; use super::super::Value;'
        when 'activity' then 'use super::super::Activity;'
        end
        component = File.read(bundle.file('component.rs'), encoding: 'UTF-8')
        tests = File.read(bundle.file('test.rs'), encoding: 'UTF-8')
        "mod extension_#{bundle.name} {\nuse super::*;\n#{component}\n#[cfg(test)] mod tests { #{imports}\n#{tests}\n}\n}\n"
      end.join + dispatch
    end

    def dispatch
      groups = @used.values.group_by { |bundle| bundle.manifest['component_kind'] }
      fields, activities, displays, decorators, dialogs, menus, palettes, empty_states, resizables, lists, icons, details = KINDS.map { |kind| groups.fetch(kind, []) }
      conditions = details.select { |bundle| bundle.manifest['record_conditions'] }
      reports = details.select { |bundle| bundle.manifest['record_report'] }
      <<~RUST
        fn render_display_component(name: &str, id: ElementId, value: &DisplayValue, window: &mut Window, cx: &mut App) -> AnyElement {
          match name { #{displays.map { |b| "\"#{b.name}\" => extension_#{b.name}::render(id, value, window, cx)," }.join} _ => div().child(value.text.clone()).into_any_element() }
        }
        fn decorate_component(name: &str, id: ElementId, content: AnyElement, text: &str, window: &mut Window, cx: &mut App) -> AnyElement {
          match name { #{decorators.map { |b| "\"#{b.name}\" => extension_#{b.name}::decorate(id, content, text, window, cx)," }.join} _ => content }
        }
        fn open_dialog_component(name: &str, request: DialogRequest, window: &mut Window, cx: &mut App) -> gpui_kit::component::dialog::DialogId {
          match name { #{dialogs.map { |b| "\"#{b.name}\" => extension_#{b.name}::open(request, window, cx)," }.join} _ => panic!("unknown dialog component") }
        }
        fn render_menu_component(name: &str, id: ElementId, label: &'static str, items: ActionItems) -> AnyElement {
          match name { #{menus.map { |b| "\"#{b.name}\" => extension_#{b.name}::render(id, label, items)," }.join} _ => panic!("unknown menu component") }
        }
        fn build_context_menu_component(name: &str, menu: gpui_kit::component::menu::PopupMenu, items: ActionItems, cx: &App) -> gpui_kit::component::menu::PopupMenu {
          match name { #{menus.map { |b| "\"#{b.name}\" => extension_#{b.name}::build(menu, items, cx)," }.join} _ => panic!("unknown menu component") }
        }
        fn open_palette_component(name: &str, request: PaletteRequest, window: &mut Window, cx: &mut App) -> gpui_kit::component::dialog::DialogId {
          match name { #{palettes.map { |b| "\"#{b.name}\" => extension_#{b.name}::open(request, window, cx)," }.join} _ => panic!("unknown command palette component") }
        }
        fn render_empty_component(name: &str, id: ElementId, request: EmptyRequest, window: &mut Window, cx: &mut App) -> AnyElement {
          match name { #{empty_states.map { |b| "\"#{b.name}\" => extension_#{b.name}::render(id, request, window, cx)," }.join} _ => panic!("unknown empty component") }
        }
        fn create_resizable_component(name: &str, cx: &mut App) -> Box<dyn ResizableControl> {
          match name { #{resizables.map { |b| "\"#{b.name}\" => extension_#{b.name}::create(cx)," }.join} _ => panic!("unknown resizable component") }
        }
        fn create_virtual_list_component(name: &str, cx: &mut App) -> Box<dyn VirtualListControl> {
          match name { #{lists.map { |b| "\"#{b.name}\" => extension_#{b.name}::create(cx)," }.join} _ => panic!("unknown virtual list component") }
        }
        fn build_icon_component(icon: IconSpec) -> gpui_kit::component::Icon {
          match icon.component { #{icons.map { |b| "\"#{b.name}\" => extension_#{b.name}::build(icon.name)," }.join} _ => panic!("unknown icon component") }
        }
        fn create_field_component(name: &str, field: &'static FieldSpec, value: &Value, changed: ComponentChange, window: &mut Window, cx: &mut App) -> Box<dyn FieldControl> {
          match name { #{fields.map { |b| "\"#{b.name}\" => extension_#{b.name}::create(field, value, changed, window, cx)," }.join} _ => panic!("unknown field component") }
        }
        fn validate_field_component(name: &str, value: &Value) -> Option<String> {
          match name { #{fields.map { |b| "\"#{b.name}\" => extension_#{b.name}::validate(value)," }.join} _ => Some("Unknown field component".into()) }
        }
        fn render_activity_component(name: &str, activity: &Activity, window: &mut Window, cx: &mut App) -> AnyElement {
          match name { #{activities.map { |b| "\"#{b.name}\" => extension_#{b.name}::render(activity, window, cx)," }.join} _ => div().into_any_element() }
        }
        fn record_details(name: &str, saved: &Values) -> RecordDetails {
          match name { #{details.map { |b| "\"#{b.name}\" => extension_#{b.name}::details(saved)," }.join} _ => panic!("unknown record details component") }
        }
        fn record_highlights(name: &str, saved: &Values) -> RecordHighlights {
          match name { #{conditions.map { |b| "\"#{b.name}\" => extension_#{b.name}::highlights(saved)," }.join} _ => Vec::new() }
        }
        fn validate_record(name: &str, draft: &Values) -> RecordErrors {
          match name { #{conditions.map { |b| "\"#{b.name}\" => extension_#{b.name}::validate_record(draft)," }.join} _ => Vec::new() }
        }
        fn report_includes(name: &str, row: &Values, mode: &str) -> bool {
          match name { #{reports.map { |b| "\"#{b.name}\" => extension_#{b.name}::report_includes(row, mode)," }.join} _ => unreachable!("compiler-checked report component") }
        }
        fn report_lines(name: &str, rows: &[&Values], grouped: bool) -> Vec<String> {
          match name { #{reports.map { |b| "\"#{b.name}\" => extension_#{b.name}::report_lines(rows, grouped)," }.join} _ => unreachable!("compiler-checked report component") }
        }
      RUST
    end
  end
end
