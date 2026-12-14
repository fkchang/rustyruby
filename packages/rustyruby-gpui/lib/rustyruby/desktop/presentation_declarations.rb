require_relative 'syntax'

module RustyRuby::Desktop
  class PresentationDeclarations
    include Syntax

    EmptyState = Struct.new(:editor, :state, :title, :description, :action, :component, :icon, :node, keyword_init: true)
    PanelLayout = Struct.new(:component, :node, keyword_init: true)
    VirtualList = Struct.new(:field, :component, :icon, :node, keyword_init: true)
    EMPTY_STATES = %w[no_records no_results].freeze

    attr_reader :empty_states, :panel_layout, :virtual_lists

    def initialize(compiler, components)
      @compiler, @components = compiler, components
      @empty_states = {}
      @virtual_lists = {}
    end

    def register_empty(node, editor)
      args, opts = options(node, 1, %w[title description action component icon icon_component])
      state = symbol(args.first)
      fail_at(args.first, 'empty_state supports :no_records and :no_results') unless EMPTY_STATES.include?(state)
      fail_at(node, "duplicate empty_state #{state} in #{editor}") if empty_states.key?([editor, state])
      empty_states[[editor, state]] = EmptyState.new(editor: editor, state: state,
        title: optional_text(opts, 'title'), description: optional_text(opts, 'description'),
        action: opts['action'] && symbol(opts['action']),
        component: opts['component'] ? symbol(opts['component']) : 'empty', icon: read_icon(node, opts), node: node)
    end

    def register_virtual_list(node, editor)
      fail_at(node, 'one virtual_list declaration is supported per editor') if virtual_lists.key?(editor)
      args, opts = options(node, 1, %w[component icon icon_component])
      virtual_lists[editor] = VirtualList.new(field: symbol(args.first),
        component: opts['component'] ? symbol(opts['component']) : 'virtual_list', icon: read_icon(node, opts), node: node)
    end

    def register_panels(node)
      fail_at(node, 'one resizable_panels declaration is supported') if panel_layout
      args, opts = options(node, 2, %w[component])
      fail_at(node, 'resizable_panels expects slots :records, :editor in that order') unless args.map { |arg| symbol(arg) } == %w[records editor]
      @panel_layout = PanelLayout.new(component: opts['component'] ? symbol(opts['component']) : 'resizable', node: node)
    end

    def resolve(app, editors, actions)
      empty_states.each_value do |empty|
        if empty.action
          action = actions[empty.action]
          fail_at(empty.node, "unknown action #{empty.action}") unless action
          editor = editors.find { |item| item.name == empty.editor }
          if empty.state == 'no_records'
            unless action.handler == 'new_record' && (action.editor.nil? || action.editor == editor.table.model_name)
              fail_at(empty.node, 'no_records action must create a record for this editor')
            end
          elsif action.handler != 'clear_search'
            fail_at(empty.node, 'no_results action must clear the search')
          end
        end
        fetch(empty.node, empty.component, 'empty')
      end
      fetch(app, 'empty', 'empty')
      fetch(panel_layout.node, panel_layout.component, 'resizable') if panel_layout
      editors.each do |editor|
        list = virtual_lists[editor.name]
        next unless list
        fail_at(list.node, 'virtual_list cannot be combined with table') unless editor.columns.empty?
        unless editor.fields.any? { |field| field.column.name == list.field && field.kind == 'Text' }
          fail_at(list.node, 'virtual_list requires a text field for its row label')
        end
        fetch(list.node, list.component, 'virtual_list')
      end
    end

    private

    def read_icon(node, opts)
      fail_at(node, 'icon_component: requires icon:') if opts['icon_component'] && !opts['icon']
      return unless opts['icon']
      name = symbol(opts['icon'])
      component = opts['icon_component'] ? symbol(opts['icon_component']) : 'icon'
      bundle = fetch(node, component, 'icon')
      fail_at(node, "unknown icon #{name} in #{component}") unless bundle.manifest.fetch('icons').include?(name)
      {name: name, component: component}
    end

    def optional_text(opts, key)
      node = opts[key]
      return unless node
      value = string(node).strip
      fail_at(node, "#{key}: must be a nonempty string") if value.empty?
      value
    end

    def fetch(node, name, kind)
      @components.fetch(name, kind: kind)
    rescue ArgumentError, Errno::ENOENT => error
      fail_at(node, error.message)
    end
  end
end
