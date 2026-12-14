module RustyRuby::Topcoat::Queries
  private

  def relation(node)
    methods = []
    while node.is_a?(Prism::CallNode)
      fail_at(node, "unexpected query block") if node.block
      methods.unshift(node)
      node = node.receiver
    end
    model = @models[node.name] if node.is_a?(Prism::ConstantReadNode)
    fail_at(node || methods.first, "expected a declared model") unless model
    includes = []
    query = "#{model.name}::all()"
    methods.each_with_index do |step, index|
      next if step.name == :all && index.zero? && args(step).empty?
      fail_at(step, "expected one query argument") unless args(step).one?
      value = args(step).first
      case step.name
      when :where
        keywords(value, step).each do |key, arg|
          field = model.fields[key] || fail_at(arg, "unknown filter #{key}")
          rhs = if parameter?(arg) && field.type == :string
            "#{@parameter}.clone()"
          else
            typed_literal(arg, field.type)
          end
          query << ".filter(#{model.name}::fields().#{key}().eq(#{rhs}))"
        end
      when :search
        fail_at(step, "expected searchable model and fragment parameter") unless model.search && parameter?(value)
        query << ".filter(#{model.name}::fields().search_#{model.search}().like_with_escape(search_pattern(&#{@parameter}), '!'))"
      when :includes
        key = identifier(value)
        unless model.parents.key?(key) || model.children.key?(key)
          fail_at(step, "unknown association #{key}")
        end
        includes << key
        query << ".include(#{model.name}::fields().#{key}())"
      when :order
        query << order_clause(model, value, step)
      when :limit
        unless value.is_a?(Prism::IntegerNode) && (1..1_000_000).cover?(value.value)
          fail_at(step, "expected a positive limit")
        end
        query << ".limit(#{value.value})"
      else
        fail_at(step, "unknown query method #{step.name}")
      end
    end
    query << ".order_by(#{model.name}::fields().id().asc()).exec(&mut db(cx)).await?"
    [model, query, includes]
  end

  def order_clause(model, value, step)
    if value.is_a?(Prism::SymbolNode)
      key, direction = identifier(value), :asc
    else
      pairs = keywords(value, step)
      fail_at(step, "order accepts one column") unless pairs.one?
      key, arg = pairs.first
      direction = identifier(arg)
    end
    fail_at(step, "invalid sort column or direction") unless model.fields.key?(key) && %i[asc desc].include?(direction)
    ".order_by(#{model.name}::fields().#{key}().#{direction}())"
  end

  def loop_variable(node)
    unless args(node).empty? && node.block.is_a?(Prism::BlockNode) && node.block.body.is_a?(Prism::StatementsNode)
      fail_at(node, "expected each with a block")
    end
    match = node.block.parameters&.slice&.match(/\A\|([a-z][a-z_0-9]*)\|\z/)
    fail_at(node, "expected one record argument") unless match
    fail_at(node, "invalid record argument") if RustyRuby::Topcoat::Models::RESERVED.include?(match[1]) || match[1] == "cx"
    match[1].to_sym
  end

  def record_loop(node)
    variable = loop_variable(node)
    if @item
      receiver = node.receiver
      unless receiver.is_a?(Prism::CallNode) && field?(receiver, *@record.children.keys) && @includes.include?(receiver.name)
        fail_at(node, "expected an included has_many association")
      end
      child = @record.children.fetch(receiver.name)
      collection = "#{@item}.#{receiver.name}.get()"
      content = with_record(child, variable, []) { render(node.block.body.body) }
      return "#[key(#{variable}.id)] for #{variable} in #{collection} { let _#{variable}_id = #{variable}.id; #{content} }"
    end
    model, query, includes = relation(node.receiver)
    content = with_record(model, variable, includes) { keyed_row(node) }
    <<~RUST
      let matches = #{query};
      if matches.is_empty() { <p>"No matching #{model.table}."</p> }
      #[key(#{variable}.id)]
      for #{variable} in &matches {
          let _#{variable}_id = #{variable}.id;
          #{content}
      }
    RUST
  end

  def with_record(model, variable, includes)
    previous = @record, @item, @includes
    @record, @item, @includes = model, variable, includes
    yield
  ensure
    @record, @item, @includes = previous
  end

  def keyed_row(node)
    rows = node.block.body.body
    row = rows.first
    unless rows.one? && call?(row) && row.name == :row && args(row).one?
      fail_at(node, "expected one keyed row")
    end
    options = keywords(args(row).first, row)
    unless options.keys == [:key] && field?(options[:key], :id)
      fail_at(row, "row key must be #{@item}.id")
    end
    stem = @record.stem
    %Q(<div class="record-row #{stem}-row" id=(format!("#{stem}-{}", #{@item}.id)) data-#{stem}-id=(#{@item}.id)>#{render(body(row))}</div>)
  end

  def record_read(node)
    fail_at(node, "expected a field") unless args(node).empty? && !node.block
    if field?(node, *@record.fields.keys)
      "(&#{@item}.#{node.name})"
    elsif node.receiver.is_a?(Prism::CallNode) && field?(node.receiver, *@record.parents.keys)
      key = node.receiver.name
      fail_at(node, "add includes(:#{key})") unless @includes.include?(key)
      fail_at(node, "unknown related field") unless @record.parents[key].fields.key?(node.name)
      "(&#{@item}.#{key}.get().#{node.name})"
    else
      fail_at(node, "unknown record field")
    end
  end

  def unless_field(node)
    test = node.predicate
    unless test.is_a?(Prism::CallNode) && test.name == :== && args(test).one? &&
        field?(test.receiver, *@record.fields.keys) && !node.else_clause && node.statements
      fail_at(node, "expected unless field == literal")
    end
    key = test.receiver.name
    value = typed_literal(args(test).first, @record.fields.fetch(key).type)
    "if #{@item}.#{key} != #{value} { #{render(node.statements.body)} }"
  end
end
