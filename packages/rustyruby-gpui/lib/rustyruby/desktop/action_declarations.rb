require_relative 'syntax'

module RustyRuby::Desktop
  class ActionDeclarations
    include Syntax

    Action = Struct.new(:id, :label, :shortcut, :handler, :editor, :predicate, keyword_init: true)
    Menu = Struct.new(:label, :component, :actions, :node, keyword_init: true)
    Palette = Struct.new(:shortcut, :component, :node, keyword_init: true)
    APP_DECLARATIONS = %i[action menu command_palette].freeze
    HANDLERS = %w[new_record save revert open_selected close_tab import_csv clear_search].freeze
    PREDICATES = %w[ready dirty selected editor].freeze
    RESERVED_KEYS = %w[primary-a primary-c primary-f primary-h primary-q primary-v primary-w primary-x primary-y primary-z primary-shift-z].freeze

    attr_reader :actions, :menus, :context_menus, :palette

    def initialize(compiler, components)
      @compiler, @components = compiler, components
      @custom_actions = {}
      @menus, @context_menus = [], {}
      @shortcuts = {}
    end

    def parse(node)
      case node.name
      when :action then parse_action(node)
      when :menu then parse_menu(node)
      when :command_palette then parse_palette(node)
      end
    end

    def register_context_menu(node, editor)
      fail_at(node, 'one context_menu declaration is supported per editor') if context_menus.key?(editor)
      _, opts = options(node, 0, %w[actions component])
      context_menus[editor] = Menu.new(component: component(opts, 'menu'), actions: references(node, opts['actions']), node: node)
    end

    def resolve(editors, import)
      @actions = builtin_actions(import, editors)
      @custom_actions.each do |id, (action, node)|
        fail_at(node, "action #{id} is reserved") if actions.key?(id) || %w[new_record save revert import_csv delete_record].include?(id)
        fail_at(node, "duplicate action label #{action.label}") if actions.values.any? { |other| other.label.casecmp?(action.label) }
        if action.editor
          editor = editors.find { |candidate| candidate.name == action.editor }
          fail_at(node, "unknown action editor #{action.editor}") unless editor
          fail_at(node, 'new_record requires create permission') unless editor.crud.include?('create')
          action.editor = editor.table.model_name
        end
        if action.handler == 'new_record' && !editors.any? { |editor| editor.crud.include?('create') }
          fail_at(node, 'new_record requires create permission')
        end
        fail_at(node, 'import_csv action requires an import_csv declaration') if action.handler == 'import_csv' && !import
        actions[id] = action
      end
      menus.each { |menu| resolve_menu(menu, 'menu') }
      context_menus.each do |name, menu|
        editor = editors.find { |candidate| candidate.name == name }
        fail_at(menu.node, 'context_menu requires a table in this editor') if editor.columns.empty?
        resolve_menu(menu, 'menu', row: true)
      end
      fetch(palette.node, palette.component, 'command_palette') if palette
    end

    private

    def parse_action(node)
      args, opts = options(node, 1, %w[label shortcut enabled], block: true)
      id = symbol(args.first)
      fail_at(node, "duplicate action #{id}") if @custom_actions.key?(id)
      fail_at(node, 'action requires a label:') unless opts['label']
      title = caption(opts['label'])
      handlers = body(node)
      fail_at(node, 'action requires exactly one supported handler') unless handlers.one?
      handler = handlers.first
      fail_at(handler, 'unsupported action handler') unless call?(handler) && HANDLERS.include?(handler.name.to_s)
      arguments, = options(handler, handler.name == :new_record ? 1 : 0)
      editor = symbol(arguments.first) if handler.name == :new_record
      predicate = symbol(opts['enabled']) if opts['enabled']
      fail_at(node, "unknown action predicate #{predicate}") if predicate && !PREDICATES.include?(predicate)
      action = Action.new(id: id, label: title, shortcut: shortcut(opts['shortcut']), handler: handler.name.to_s, editor: editor, predicate: predicate)
      @custom_actions[id] = [action, node]
    end

    def parse_menu(node)
      args, opts = options(node, 1, %w[actions component])
      title = caption(args.first)
      fail_at(node, "duplicate menu #{title}") if menus.any? { |menu| menu.label.casecmp?(title) }
      menus << Menu.new(label: title, component: component(opts, 'menu'), actions: references(node, opts['actions']), node: node)
    end

    def parse_palette(node)
      fail_at(node, 'one command_palette declaration is supported') if palette
      _, opts = options(node, 0, %w[shortcut component])
      key = opts['shortcut'] ? shortcut(opts['shortcut']) : shortcut(node, default: 'primary-k')
      @palette = Palette.new(shortcut: key,
        component: component(opts, 'command_palette'), node: node)
    end

    def resolve_menu(menu, kind, row: false)
      menu.actions.each do |id|
        action = actions[id]
        fail_at(menu.node, "unknown action #{id}") unless action
        fail_at(menu.node, "action #{id} cannot target a record row") if row && action.handler != 'open_selected'
      end
      fetch(menu.node, menu.component, kind)
    end

    def fetch(node, name, kind)
      @components.fetch(name, kind: kind)
    rescue ArgumentError, Errno::ENOENT => error
      fail_at(node, error.message)
    end

    def caption(node)
      title = string(node).strip
      fail_at(node, 'action and menu labels must be nonempty single-line strings') if title.empty? || title.match?(/[[:cntrl:]]/)
      title
    end

    def references(node, list)
      fail_at(node, 'actions: expects a nonempty array of distinct action symbols') unless list.is_a?(Prism::ArrayNode) && !list.elements.empty?
      ids = list.elements.map { |element| symbol(element) }
      fail_at(node, 'actions: expects a nonempty array of distinct action symbols') unless ids.uniq == ids
      ids
    end

    def component(opts, fallback) = opts['component'] ? symbol(opts['component']) : fallback

    def shortcut(node, default: nil)
      return unless node
      value = default || string(node)
      parts = value.downcase.split('-', -1)
      key = parts.pop
      mods = parts.drop(1)
      unless parts.first == 'primary' && key&.match?(/\A[a-z0-9]\z/) && mods.uniq == mods && (mods - %w[alt shift]).empty?
        fail_at(node, 'shortcut: expects primary- with optional alt/shift and one letter or digit')
      end
      normalized = ['primary', *mods.sort, key].join('-')
      fail_at(node, "shortcut #{normalized} is reserved") if RESERVED_KEYS.include?(normalized)
      fail_at(node, "duplicate shortcut #{normalized}") if @shortcuts.key?(normalized)
      @shortcuts[normalized] = true
      normalized
    end

    def builtin_actions(import, editors)
      definitions = []
      definitions << ['new_record', 'New record', 'primary-n'] if editors.any? { |editor| editor.crud.include?('create') }
      if editors.any? { |editor| (editor.crud & %w[create update]).any? }
        definitions << ['save', 'Save', 'primary-s'] << ['revert', 'Revert', nil]
      end
      definitions.concat([
        ['open_selected', 'Open selected', 'enter'], ['close_tab', 'Close tab', 'primary-w'],
        ['quit', 'Quit', 'primary-q'], ['clear_search', 'Clear search', nil]
      ])
      definitions << ['delete_record', 'Delete record', nil] if editors.any? { |editor| editor.crud.include?('delete') }
      definitions << ['import_csv', 'Import CSV...', 'primary-i'] if import
      definitions.to_h do |id, label, key|
        [id, Action.new(id: id, label: label, shortcut: @shortcuts.key?(key) ? nil : key, handler: id)]
      end
    end
  end
end
