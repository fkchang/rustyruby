require "rustyruby/desktop"
require_relative "syntax"
require_relative "components"
require_relative "action_declarations"
require_relative "presentation_declarations"

module RustyRuby::Desktop
  Field = Struct.new(:column, :kind, :target, :label, :required, :email, :min, :max, :options, :searchable, :component, :tooltip, :tooltip_component, :keymap, :language, keyword_init: true)
  FormSection = Struct.new(:title, :fields, keyword_init: true)
  Report = Struct.new(:title, :component, :group_label, :filter_label, keyword_init: true)
  Definition = Struct.new(:name, :table, :fields, :title, :columns, :column_styles, :details, :crud,
    :sections, :search_label, :search_fields, :report, keyword_init: true)

  class Parser
    include Syntax
    attr_reader :app_name, :title, :editors, :components, :import, :feedback, :action_declarations, :presentations

    def initialize(compiler, schema, component_root: Dir.pwd)
      @compiler, @schema = compiler, schema
      @editors = []
      @components = Components.new(component_root)
      @action_declarations = ActionDeclarations.new(compiler, @components)
      @presentations = PresentationDeclarations.new(compiler, @components)
    end

    def parse(declarations)
      app = declarations.first
      fail_at(app, 'expected one desktop') unless declarations.one?
      positional, opts = options(app, 1, %w[title], block: true)
      @app_name = string(positional.first)
      @title = opts['title'] ? string(opts['title']) : @app_name
      fail_at(app, 'title: must not be empty') if opts['title'] && title.strip.empty?
      nodes = body(app)
      nodes.select { |node| call?(node, :use_component) }.each do |node|
        args, opts = options(node, 1, ['from'])
        fail_at(node, 'use_component requires from: directory') unless opts['from']
        components.import(symbol(args.first), string(opts['from']))
      end
      nodes.reject { |node| call?(node, :use_component) }.each do |node|
        if call?(node, :feedback)
          args, = options(node, 1)
          fail_at(node, 'one feedback declaration is supported') if @feedback
          @feedback = symbol(args.first)
          fetch_component(node, feedback, kind: 'display')
        elsif call?(node, :import_csv)
          parse_import(node)
        elsif call?(node, :resizable_panels)
          presentations.register_panels(node)
        elsif ActionDeclarations::APP_DECLARATIONS.any? { |name| call?(node, name) }
          action_declarations.parse(node)
        else editor(node)
        end
      end
      fail_at(app, 'desktop requires editors') if editors.empty?
      fail_at(app, 'each schema model needs exactly one editor') unless editors.map(&:table).sort_by(&:name) == @schema.tables.sort_by(&:name)
      if @import
        editor = editors.find { |candidate| candidate.table.model_name == @import[:model] }
        fail_at(app, 'unknown import_csv model') unless editor
        fail_at(app, 'import_csv requires create permission') unless editor.crud.include?('create')
      end
      action_declarations.resolve(editors, @import)
      presentations.resolve(app, editors, action_declarations.actions)
      @feedback ||= 'alert'
      fetch_component(app, feedback, kind: 'display')
      declare_component_dependencies(app)
      @compiler.declaration_dependency(app, 'csv', '=1.4.0') if @import
      self
    rescue ArgumentError, Errno::ENOENT => error
      fail_at(app, error.message)
    end

    private

    def declare_component_dependencies(node)
      kit_version = '=0.13.0'
      features = components.used.values.flat_map { |bundle| bundle.manifest.fetch('gpui_features', []) }.uniq.sort
      options = features.empty? ? {} : {features: features}
      @compiler.declaration_dependency(node, 'gpui-kit', kit_version, **options)
      components.used.each_value do |bundle|
        bundle.manifest.fetch('dependencies', {}).each do |name, version|
          next if name == 'gpui-kit' && version == kit_version
          @compiler.declaration_dependency(node, name, version)
        end
      end
    end

    def parse_import(node)
      args, opts = options(node, 1, %w[progress spinner review_dialog dialog])
      fail_at(node, 'one import_csv declaration is supported') if @import
      fail_at(node, 'import_csv expects a model') unless args.first.is_a?(Prism::ConstantReadNode)
      review = boolean_option(node, opts, 'review_dialog')
      fail_at(node, 'dialog: requires review_dialog: true') if opts['dialog'] && !review
      progress, spinner, dialog = %w[progress spinner dialog].map { |key| opts[key] ? symbol(opts[key]) : key }
      fetch_component(node, progress, kind: 'activity')
      fetch_component(node, spinner, kind: 'activity')
      fetch_component(node, dialog, kind: 'dialog') if review
      @import = {model: args.first.name.to_s, progress: progress, spinner: spinner, review_dialog: review, dialog: dialog}
    end

    def fetch_component(node, name, kind:)
      components.fetch(name, kind: kind)
    rescue ArgumentError, Errno::ENOENT => error
      fail_at(node, error.message)
    end

    def editor(node)
      fail_at(node, 'desktop expects editor declarations') unless call?(node, :editor)
      positional, opts = options(node, 1, %w[model title details crud confirm search_label search_fields], block: true)
      name = symbol(positional.first)
      model = opts['model']
      fail_at(node, 'model: expects a schema class') unless model.is_a?(Prism::ConstantReadNode)
      table = @schema.tables.find { |table| table.model_name == model.name.to_s }
      fail_at(model, 'unknown schema model') unless table
      fail_at(node, 'duplicate editor name or model') if editors.any? { |e| e.name == name || e.table == table }
      fields, sections, actions, columns, report = [], [], nil, nil, nil
      styles = {}
      body(node).each do |item|
        if call?(item, :field)
          fields << field(item, table)
        elsif call?(item, :section)
          sections << form_section(item)
        elsif call?(item, :report)
          fail_at(item, 'one report is supported per editor') if report
          report = parse_report(item)
        elsif call?(item, :table)
          fail_at(item, 'table expects column names once, without a block') if columns || item.block || args(item).empty?
          columns = args(item).map { |arg| symbol(arg) }
        elsif call?(item, :column)
          names, style = options(item, 1, %w[as tones])
          key = symbol(names.first)
          fail_at(item, 'column requires as: display component') unless style['as']
          fail_at(item, 'duplicate column presentation') if styles.key?(key)
          component = symbol(style['as'])
          fetch_component(item, component, kind: 'display')
          styles[key] = {component: component, tones: tone_options(item, style['tones'])}
        elsif call?(item, :actions)
          fail_at(item, 'duplicate actions') if actions
          fail_at(item, 'actions does not take a block') if item.block
          actions = args(item).map { |arg| symbol(arg) }
          fail_at(item, 'supported actions are :save, :revert') unless actions.sort == %w[revert save]
        elsif call?(item, :context_menu)
          action_declarations.register_context_menu(item, name)
        elsif call?(item, :empty_state)
          presentations.register_empty(item, name)
        elsif call?(item, :virtual_list)
          presentations.register_virtual_list(item, name)
        else fail_at(item, 'editor expects field, section, table, column, report, actions, context_menu, empty_state or virtual_list')
        end
      end
      field_names = fields.map { |f| f.column.name }
      fail_at(node, 'declare every model field exactly once') unless field_names.sort == table.fields.map(&:name).sort
      unless sections.empty?
        fail_at(node, 'section titles must be unique') unless sections.map(&:title).uniq.length == sections.length
        fail_at(node, 'sections must place every field exactly once') unless sections.flat_map(&:fields).sort == field_names.sort
      end
      search_label = string(opts['search_label']) if opts['search_label']
      fail_at(node, 'search_label: must not be empty') if search_label&.strip&.empty?
      search_fields = literal_symbols(opts['search_fields'], 'search_fields:') if opts['search_fields']
      if search_fields && (search_fields.uniq != search_fields || (search_fields - field_names).any?)
        fail_at(node, 'search_fields: expects distinct declared fields')
      end
      title = opts['title'] ? symbol(opts['title']) : fields.find { |field| field.kind == 'Text' }&.column&.name
      fail_at(node, 'editor needs a text title field') unless fields.any? { |field| field.kind == 'Text' && field.column.name == title }
      columns = (columns || []).map do |key|
        field = fields.find { |field| field.column.name == key || (field.target && field.column.name == "#{key}_id") }
        fail_at(node, "unknown table column #{key}") unless field
        field.column.name
      end
      fail_at(node, 'duplicate table column') unless columns.uniq == columns
      column_styles = styles.each_with_object({}) do |(key, style), result|
        field = fields.find { |field| field.column.name == key || (field.target && field.column.name == "#{key}_id") }
        fail_at(node, "column presentation requires a declared table column #{key}") unless field && columns.include?(field.column.name)
        fail_at(node, 'duplicate column presentation') if result.key?(field.column.name)
        result[field.column.name] = style
      end
      details = symbol(opts['details']) if opts['details']
      fetch_component(node, details, kind: 'record_details') if details
      editors << Definition.new(name: name, table: table, fields: fields, title: title, columns: columns,
        column_styles: column_styles, details: details, crud: editor_crud(node, opts), sections: sections,
        search_label: search_label, search_fields: search_fields, report: report)
    end

    def parse_report(node)
      positional, opts = options(node, 1, %w[component group_label filter_label])
      fail_at(node, 'report requires component:, group_label: and filter_label:') unless opts.size == 3
      component = symbol(opts['component'])
      bundle = fetch_component(node, component, kind: 'record_details')
      fail_at(node, 'report component must declare record_report') unless bundle.manifest['record_report']
      title, group_label, filter_label = [positional.first, opts['group_label'], opts['filter_label']].map { |arg| string(arg) }
      fail_at(node, 'report labels must not be empty') if [title, group_label, filter_label].any? { |label| label.strip.empty? }
      Report.new(title: title, component: component, group_label: group_label, filter_label: filter_label)
    end

    def form_section(node)
      positional, opts = options(node, 1, %w[fields])
      title = string(positional.first)
      fail_at(node, 'section requires a title and fields: array') if title.strip.empty? || !opts['fields']
      fields = literal_symbols(opts['fields'], 'fields:')
      fail_at(node, 'section requires at least one field') if fields.empty?
      FormSection.new(title: title, fields: fields)
    end

    def editor_crud(node, opts)
      allowed = %w[create read update delete]
      actions = opts['crud'] ? literal_symbols(opts['crud'], 'crud:') : %w[create read update]
      unless actions.include?('read') && actions.uniq == actions && (actions - allowed).empty?
        fail_at(node, 'crud: expects unique create, read, update or delete actions and requires read')
      end
      confirm = opts['confirm'] ? literal_symbols(opts['confirm'], 'confirm:') : []
      expected = actions.include?('delete') ? ['delete'] : []
      fail_at(node, 'confirm: must be [:delete] when deletion is enabled') unless confirm == expected
      actions
    end

    def literal_symbols(node, option)
      fail_at(node, "#{option} expects a literal symbol array") unless node.is_a?(Prism::ArrayNode)
      node.elements.map { |element| symbol(element) }
    end

    def field(node, table)
      positional, opts = options(node, 1, %w[required format label multiline min max options searchable as tooltip tooltip_component keymap language])
      name = symbol(positional.first)
      relation = table.relationships.fetch('belongs_to', []).find { |key| name == key || name == "#{key}_id" }
      column = table.fields.find { |column| column.name == (relation ? "#{relation}_id" : name) }
      fail_at(node, 'unknown field or association') unless column
      target = @schema.tables.find { |table| table.model_name.gsub(/([a-z])([A-Z])/, '\1_\2').downcase == relation } if relation
      kind = relation ? 'Reference' : {'string' => 'Text', 'boolean' => 'Boolean', 'integer' => 'Integer'}.fetch(column.type)
      required = opts['required']
      fail_at(node, 'required: expects true or false') if required && ![Prism::TrueNode, Prism::FalseNode].any? { |type| required.is_a?(type) }
      fail_at(node, 'association is required by the non-null schema') if relation && required.is_a?(Prism::FalseNode)
      format = opts['format'] && symbol(opts['format'])
      fail_at(node, 'format: supports :email on text fields') if format && (format != 'email' || kind != 'Text')
      fail_at(node, 'required: is only meaningful for text and associations') if required && !%w[Text Reference].include?(kind)
      multiline = boolean_option(node, opts, 'multiline')
      searchable = boolean_option(node, opts, 'searchable')
      fail_at(node, 'multiline: needs a plain string field') if multiline && (kind != 'Text' || format || opts['options'])
      fail_at(node, 'searchable: needs an association') if searchable && !relation
      choices = []
      if opts['options']
        fail_at(node, 'options: needs a nonempty array of distinct strings on a string field') unless kind == 'Text' && opts['options'].is_a?(Prism::ArrayNode)
        choices = opts['options'].elements.map { |choice| string(choice) }
        fail_at(node, 'options: must be nonempty, distinct and contain no empty values') if choices.empty? || choices.uniq != choices || choices.any?(&:empty?)
        fail_at(node, 'format: cannot be combined with options:') if format
        kind = 'Select'
      end
      bounds = %w[min max].map do |key|
        value = opts[key]
        fail_at(node, "#{key}: needs an i64 literal on an integer field") if value && (kind != 'Integer' || !value.is_a?(Prism::IntegerNode) || !value.value.between?(-(2**63), 2**63 - 1))
        value&.value
      end
      fail_at(node, 'min: must not exceed max:') if bounds.all? && bounds.first > bounds.last
      kind = 'Textarea' if multiline
      component = opts['as'] && symbol(opts['as'])
      languages = []
      if component
        bundle = fetch_component(node, component, kind: 'field')
        fail_at(node, 'custom field component requires its declared string schema type and no other rendering options') unless column.type == bundle.manifest['schema_type'] && !relation && !format && !multiline && !opts['options']
        kind = 'Custom'
        languages = bundle.manifest.fetch('languages', [])
      end
      language = field_language(node, opts['language'], languages)
      keymap = opts['keymap'] ? symbol(opts['keymap']) : 'platform'
      fail_at(node, 'keymap: expects :platform or :emacs') unless %w[platform emacs].include?(keymap)
      fail_at(node, 'keymap: needs a text field') if opts['keymap'] && language.nil? && !%w[Text Textarea].include?(kind)
      tooltip = opts['tooltip'] ? string(opts['tooltip']) : ''
      fail_at(node, 'tooltip: must not be empty') if opts['tooltip'] && tooltip.strip.empty?
      fail_at(node, 'tooltip_component: requires tooltip: text') if opts['tooltip_component'] && !opts['tooltip']
      tooltip_component = opts['tooltip_component'] ? symbol(opts['tooltip_component']) : 'tooltip'
      fetch_component(node, tooltip_component, kind: 'decorator') unless tooltip.empty?
      Field.new(column: column, kind: kind, target: target&.model_name, required: kind == 'Reference' || required.is_a?(Prism::TrueNode),
        email: format == 'email', label: opts['label'] ? string(opts['label']) : label(relation || name),
        min: bounds.first, max: bounds.last, options: choices, searchable: searchable, component: component, tooltip: tooltip, tooltip_component: tooltip_component, keymap: keymap, language: language)
    end

    def field_language(node, option, languages)
      if languages.empty?
        fail_at(node, 'language: needs a language-aware field component') if option
        return
      end
      language = symbol(option) if option
      fail_at(node, "language: expects #{languages.map { |name| ":#{name}" }.join(' or ')}") unless languages.include?(language)
      language
    end

    def tone_options(node, value)
      return {} unless value
      fail_at(node, 'tones: expects a literal hash') unless value.is_a?(Prism::HashNode)
      value.elements.each_with_object({}) do |pair, result|
        fail_at(node, 'tones: expects literal labels and tones') unless pair.is_a?(Prism::AssocNode) && [Prism::SymbolNode, Prism::StringNode].any? { |type| pair.key.is_a?(type) }
        key = pair.key.unescaped
        tone = symbol(pair.value)
        fail_at(node, 'tone must be neutral, info, success, warning or danger') unless %w[neutral info success warning danger].include?(tone)
        fail_at(node, 'duplicate tone label') if result.key?(key)
        result[key] = tone
      end
    end

    def boolean_option(node, opts, key)
      value = opts[key]
      fail_at(node, "#{key}: expects true or false") if value && ![Prism::TrueNode, Prism::FalseNode].any? { |type| value.is_a?(type) }
      value.is_a?(Prism::TrueNode)
    end
  end
end
