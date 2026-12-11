require 'rustyruby/desktop'
require 'rustyruby/contribution_bundle'

module RustyRuby::Desktop
  class Components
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
      bundle = @local[name] || load_bundle(File.join(__dir__, 'components', name))
      raise ArgumentError, "#{name} is not a #{kind} component" unless bundle.manifest['component_kind'] == kind
      @used[name] = bundle
      bundle
    end

    def load_bundle(path)
      bundle = RustyRuby::ContributionBundle.new(path)
      manifest = bundle.manifest
      raise ArgumentError, 'expected a gpui-kit-component bundle' unless bundle.kind == 'gpui-kit-component'
      raise ArgumentError, 'component_kind must be field or activity' unless %w[field activity].include?(manifest['component_kind'])
      if manifest['component_kind'] == 'field'
        raise ArgumentError, 'field components currently bind string values' unless manifest['schema_type'] == 'string'
      end
      raise ArgumentError, 'component requires component.rs and test.rs' unless %w[component.rs test.rs].all? { |file| manifest['files'].include?(file) }
      deps = manifest.fetch('dependencies', {})
      raise ArgumentError, 'dependencies must map crate names to version strings' unless deps.is_a?(Hash) && deps.all? { |key, value| key.match?(/\A[a-zA-Z_][a-zA-Z0-9_-]*\z/) && value.is_a?(String) && !value.empty? }
      bundle
    end

    def emit
      @used.values.map do |bundle|
        imports = bundle.manifest['component_kind'] == 'field' ? 'use super::validate; use super::super::Value;' : 'use super::super::Activity;'
        "mod extension_#{bundle.name} {\nuse super::*;\n#{File.read(bundle.file('component.rs'))}\n#[cfg(test)] mod tests { #{imports}\n#{File.read(bundle.file('test.rs'))}\n}\n}\n"
      end.join + dispatch
    end

    def dispatch
      fields = @used.values.select { |bundle| bundle.manifest['component_kind'] == 'field' }
      activities = @used.values.select { |bundle| bundle.manifest['component_kind'] == 'activity' }
      <<~RUST
        fn create_field_component(name: &str, field: &'static FieldSpec, value: &Value, changed: ComponentChange, window: &mut Window, cx: &mut App) -> Box<dyn FieldControl> {
          match name { #{fields.map { |b| "\"#{b.name}\" => extension_#{b.name}::create(field, value, changed, window, cx)," }.join} _ => panic!("unknown field component") }
        }
        fn validate_field_component(name: &str, value: &Value) -> Option<String> {
          match name { #{fields.map { |b| "\"#{b.name}\" => extension_#{b.name}::validate(value)," }.join} _ => Some("Unknown field component".into()) }
        }
        fn render_activity_component(name: &str, activity: &Activity, window: &mut Window, cx: &mut App) -> AnyElement {
          match name { #{activities.map { |b| "\"#{b.name}\" => extension_#{b.name}::render(activity, window, cx)," }.join} _ => div().into_any_element() }
        }
      RUST
    end
  end
end
