require "rustyruby/desktop"
require_relative "syntax"
require_relative "components"

module RustyRuby::Desktop
  Field = Struct.new(:column, :kind, :target, :label, :required, :email, :min, :max, :options, :searchable, :component, keyword_init: true)
  Definition = Struct.new(:name, :table, :fields, :title, :columns, keyword_init: true)

  class Parser
    include Syntax
    attr_reader :title, :editors, :components, :import

    def initialize(compiler, schema, component_root: Dir.pwd)
      @compiler, @schema = compiler, schema
      @editors = []
      @components = Components.new(component_root)
    end

    def parse(declarations)
      app = declarations.first
      fail_at(app, 'expected one desktop') unless declarations.one?
      positional, = options(app, 1, block: true)
      @title = string(positional.first)
      nodes = body(app)
      nodes.select { |node| call?(node, :use_component) }.each do |node|
        args, opts = options(node, 1, ['from'])
        fail_at(node, 'use_component requires from: directory') unless opts['from']
        components.import(symbol(args.first), string(opts['from']))
      end
      nodes.reject { |node| call?(node, :use_component) }.each do |node|
        if call?(node, :import_csv)
          args, opts = options(node, 1, %w[progress spinner])
          fail_at(node, 'one import_csv declaration is supported') if @import
          fail_at(node, 'import_csv expects a model, progress: and spinner:') unless args.first.is_a?(Prism::ConstantReadNode) && opts.keys.sort == %w[progress spinner]
          @import = {model: args.first.name.to_s, progress: symbol(opts['progress']), spinner: symbol(opts['spinner'])}
          components.fetch(@import[:progress], kind: 'activity'); components.fetch(@import[:spinner], kind: 'activity')
        else editor(node)
        end
      end
      fail_at(app, 'desktop requires editors') if editors.empty?
      fail_at(app, 'each schema model needs exactly one editor') unless editors.map(&:table).sort_by(&:name) == @schema.tables.sort_by(&:name)
      fail_at(app, 'unknown import_csv model') if @import && !editors.any? { |editor| editor.table.model_name == @import[:model] }
      components.used.each_value { |bundle| bundle.manifest.fetch('dependencies', {}).each { |name, version| @compiler.declaration_dependency(app, name, version) } }
      @compiler.declaration_dependency(app, 'csv', '=1.4.0') if @import
      self
    rescue ArgumentError, Errno::ENOENT => error
      fail_at(app, error.message)
    end

    private

    def editor(node)
      fail_at(node, 'desktop expects editor declarations') unless call?(node, :editor)
      positional, opts = options(node, 1, %w[model title], block: true)
      name = symbol(positional.first)
      model = opts['model']
      fail_at(node, 'model: expects a schema class') unless model.is_a?(Prism::ConstantReadNode)
      table = @schema.tables.find { |table| table.model_name == model.name.to_s }
      fail_at(model, 'unknown schema model') unless table
      fail_at(node, 'duplicate editor name or model') if editors.any? { |e| e.name == name || e.table == table }
      fields, actions, columns = [], nil, nil
      body(node).each do |item|
        if call?(item, :field)
          fields << field(item, table)
        elsif call?(item, :table)
          fail_at(item, 'table expects column names once, without a block') if columns || item.block || args(item).empty?
          columns = args(item).map { |arg| symbol(arg) }
        elsif call?(item, :actions)
          fail_at(item, 'duplicate actions') if actions
          fail_at(item, 'actions does not take a block') if item.block
          actions = args(item).map { |arg| symbol(arg) }
          fail_at(item, 'supported actions are :save, :revert') unless actions.sort == %w[revert save]
        else fail_at(item, 'editor expects field, table or actions')
        end
      end
      fail_at(node, 'declare every model field exactly once') unless fields.map { |f| f.column.name }.sort == table.fields.map(&:name).sort
      title = opts['title'] ? symbol(opts['title']) : fields.find { |field| field.kind == 'Text' }&.column&.name
      fail_at(node, 'editor needs a text title field') unless fields.any? { |field| field.kind == 'Text' && field.column.name == title }
      columns = (columns || []).map do |key|
        field = fields.find { |field| field.column.name == key || (field.target && field.column.name == "#{key}_id") }
        fail_at(node, "unknown table column #{key}") unless field
        field.column.name
      end
      fail_at(node, 'duplicate table column') unless columns.uniq == columns
      editors << Definition.new(name: name, table: table, fields: fields, title: title, columns: columns)
    end

    def field(node, table)
      positional, opts = options(node, 1, %w[required format label multiline min max options searchable as])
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
      if component
        bundle = components.fetch(component, kind: 'field')
        fail_at(node, 'custom field component requires its declared string schema type and no other rendering options') unless column.type == bundle.manifest['schema_type'] && !relation && !format && !multiline && !opts['options']
        kind = 'Custom'
      end
      Field.new(column: column, kind: kind, target: target&.model_name, required: kind == 'Reference' || required.is_a?(Prism::TrueNode),
        email: format == 'email', label: opts['label'] ? string(opts['label']) : label(relation || name),
        min: bounds.first, max: bounds.last, options: choices, searchable: searchable, component: component)
    end

    def boolean_option(node, opts, key)
      value = opts[key]
      fail_at(node, "#{key}: expects true or false") if value && ![Prism::TrueNode, Prism::FalseNode].any? { |type| value.is_a?(type) }
      value.is_a?(Prism::TrueNode)
    end
  end
end
