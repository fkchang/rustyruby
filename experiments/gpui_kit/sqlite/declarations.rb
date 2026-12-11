module GpuiSpike
  module FormDeclarations
    def declare(node)
      fail_at(node, 'expected form declaration') unless call?(node)
      case node.name
      when :component
        args, = options(node, 1, block: true)
        fail_at(node, 'spike supports one reusable component type') if @component
        @component = Component.new(@compiler, symbol(args.first), body(node))
      when :record then record(node)
      when :tab then tab(node)
      when :submit
        args, = options(node, 1, block: true)
        fail_at(node, 'duplicate submit') if @submit
        @submit_label, @submit = string(args.first), node
      else fail_at(node, "unsupported form declaration #{node.name}")
      end
    end

    def reference(node)
      fail_at(node, 'expected a named record or component') unless call?(node) && args(node).empty? && !node.block
      node.name.to_s
    end

    def record(node)
      positional, = options(node, 2)
      name = symbol(positional.first)
      find = positional.last
      fail_at(node, 'record expects Profile.find(integer_id)') unless find.is_a?(Prism::CallNode) &&
        find.receiver.is_a?(Prism::ConstantReadNode) && find.receiver.name.to_s == @table.model_name &&
        find.name == :find && !find.block && !find.safe_navigation? && args(find).one? &&
        args(find).first.is_a?(Prism::IntegerNode) && args(find).first.value.between?(1, 2**63 - 1)
      id = args(find).first.value
      fail_at(node, 'duplicate record name or id') if @records.any? { |r| r[:name] == name || r[:id] == id }
      @records << {name: name, id: id}
    end

    def tab(node)
      positional, opts = options(node, 3, ['as'])
      fail_at(node, 'tab needs as: for access to its values') unless opts['as']
      @tabs << {label: string(positional[0]), component: symbol(positional[1]),
        record: reference(positional[2]), name: symbol(opts['as']), node: node}
    end

    def validate(app)
      fail_at(app, 'form needs component, records, tabs and submit') unless @component && @records.any? && @tabs.any? && @submit
      fields = @table.fields.map(&:name)
      fail_at(app, 'expose exactly the model fields for this spike') unless @component.exposed.sort == fields.sort
      @table.fields.each do |field|
        expected = {'string' => :string, 'boolean' => :bool}[field.type]
        fail_at(app, "exposed field #{field.name} must match schema") unless expected && @component.states[field.name]&.first == expected
      end
      fail_at(app, 'each record needs exactly one tab, in record order') unless @tabs.map { |t| t[:record] } == @records.map { |r| r[:name] }
      fail_at(app, 'duplicate tab alias') unless @tabs.map { |t| t[:name] }.uniq.size == @tabs.size
      fail_at(app, 'record and tab names must differ') unless (@tabs.map { |t| t[:name] } & @records.map { |r| r[:name] }).empty?
      @tabs.each { |t| fail_at(t[:node], 'unknown component') unless t[:component] == @component.name }
      body(@submit).each { |node| save(node) }
      fail_at(@submit, 'submit must save each record exactly once') unless @saves.sort == (0...@records.size).to_a
    end

    def save(node)
      fail_at(node, 'submit expects save record, from: component.values') unless call?(node, :save)
      positional, opts = options(node, 1, ['from'])
      target = @records.index { |r| r[:name] == reference(positional.first) }
      fail_at(node, 'unknown save record') unless target
      values = opts['from']
      fail_at(node, 'from: expects component.values') unless values.is_a?(Prism::CallNode) &&
        values.name == :values && values.receiver && !values.safe_navigation? && !values.block && args(values).empty?
      source = @tabs.index { |t| t[:name] == reference(values.receiver) }
      fail_at(node, 'values must come from the tab loaded with this record') unless source == target
      @saves << target
    end
  end
end
