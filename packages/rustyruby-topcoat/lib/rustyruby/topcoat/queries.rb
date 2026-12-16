require_relative "bulk"

module RustyRuby::Topcoat::Queries
  include RustyRuby::Topcoat::Bulk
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
    report = roster_report(model, methods)
    per_page = pagination_size(methods)
    bulk = bulk_options(model, methods, per_page)
    sort = selectable_order(model, methods)
    filter = selectable_filter(model, methods)
    query = "#{model.name}::all()"
    modifiers = +""
    methods.each_with_index do |step, index|
      next if %i[filterable bulk_toggle roster_report].include?(step.name)
      next if step.name == :all && index.zero? && args(step).empty?
      fail_at(step, "expected one query argument") unless args(step).one? || (step.name == :search && args(step).size == 2)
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
        fail_at(step, "expected searchable model and fragment parameter") unless model.search.any? && parameter?(value)
        predicates = search_fields(model, step).map do |key|
          "#{model.name}::fields().#{search_column(model, key)}().like_with_escape(search_pattern(&#{@parameter}), '!')"
        end
        query << ".filter(#{predicates.reduce { |a, b| "#{a}.or(#{b})" }})"
      when :includes
        key = identifier(value)
        unless model.parents.key?(key) || model.children.key?(key)
          fail_at(step, "unknown association #{key}")
        end
        includes << key
        modifiers << ".include(#{model.name}::fields().#{key}())"
      when :sortable
        modifiers << ".order_by(_order)"
      when :order
        modifiers << order_clause(model, value, step)
      when :limit
        unless value.is_a?(Prism::IntegerNode) && (1..1_000_000).cover?(value.value)
          fail_at(step, "expected a positive limit")
        end
        modifiers << ".limit(#{value.value})"
      else
        fail_at(step, "unknown query method #{step.name}")
      end
    end
    modifiers << ".order_by(#{model.name}::fields().id().asc())"
    if bulk
      @mutating = true
      @bulk_procedure = bulk_procedure(bulk, query, modifiers, filter, sort, per_page)
    end
    declarations = +""
    controls = +""
    if filter
      declarations << "let _base = #{query};\n"
      declarations << choice_declaration("_filter", "_filtered", filter)
      controls << choice_control("_filter", "Filter", filter, per_page)
      query = "_filtered"
    end
    if sort
      declarations << choice_declaration("_sort", "_order", sort)
      controls << choice_control("_sort", "Sort by", sort, per_page)
    end
    fetch = if per_page
      paged_query(query, modifiers, per_page)
    else
      "let matches = #{query}#{modifiers}.exec(&mut db(cx)).await?;"
    end
    controls = %Q(<div class="query-controls">#{controls}</div>) unless controls.empty?
    toolbar = bulk ? bulk_toolbar(bulk, filter, sort) : ""
    [model, declarations + fetch + controls + report + toolbar, includes, per_page, bulk]
  end

  # The report consumes the same ordered rows that are rendered below it.
  # The shared helpers own the predicate, aggregate arithmetic and formatting.
  def roster_report(model, methods)
    step = methods.find { |method| method.name == :roster_report }
    return "" unless step
    if !@parameter || model.name != :CrewMember || args(step).size != 1 ||
        methods.last != step || methods.any? { |m| %i[limit paginate].include?(m.name) } ||
        methods.count { |m| m.name == :roster_report } != 1
      fail_at(step, "roster_report must end an unpaged crew fragment query")
    end
    options = keywords(args(step).first, step)
    unless options.keys.sort == %i[filter_label group_by group_label input title] &&
        %i[title group_label filter_label].all? { |k| options[k].is_a?(Prism::StringNode) }
      fail_at(step, "expected report title, group_by, input and group and filter labels")
    end
    group = identifier(options[:group_by])
    input = identifier(options[:input])
    unless model.fields[group]&.type == :string && model.fields[input]&.type == :nonnegative_integer
      fail_at(step, "expected a text grouping field and a stored 64-bit integer input")
    end
    @uses_computed = true
    buttons = {"all" => '"All"', "overtime" => literal(options[:filter_label]), "regular" => '"Regular"'}
    radios = buttons.map do |value, label|
      <<~RUST
        <label><input type="radio" name="shift-mode" value="#{value}"
            :checked=$(_mode.get() == "#{value}".to_owned())
            @change=$(|e: Event| _mode.set(e.target.value))>#{label}</label>
      RUST
    end
    <<~RUST
      let _mode = signal(cx, || "all".to_owned());
      let _grouped = signal(cx, || false);
      let mode = _mode.get();
      let matches = matches.into_iter()
          .filter(|row| computed::roster_includes(&mode, row.#{input})).collect::<Vec<_>>();
      let report_rows = matches.iter()
          .map(|row| (row.#{group}.clone(), row.#{input})).collect::<Vec<_>>();
      let lines = computed::roster_report(&report_rows, _grouped.get());
      <div class="roster-report">
          <h3>#{literal(options[:title])}</h3>
          <div class="report-controls">
              <div role="radiogroup" aria-label="Shift filter">#{radios.join}</div>
              <label><input type="checkbox" :checked=$(_grouped.get())
                  @change=$(|e: Event| _grouped.set(e.target.checked))>"Group by " #{literal(options[:group_label])}</label>
          </div>
          <div class="report-lines" aria-live="polite">
              for line in &lines { <p>(line)</p> }
          </div>
      </div>
    RUST
  end

  def search_fields(model, step)
    return model.search if args(step).one?
    options = keywords(args(step).last, step)
    list = options[:fields]
    unless options.keys == [:fields] && list.is_a?(Prism::ArrayNode) && list.elements.any?
      fail_at(step, "expected search fields")
    end
    keys = list.elements.map { |key| identifier(key) }
    fail_at(step, "expected distinct searchable fields") unless keys.uniq == keys && (keys - model.search).empty?
    keys
  end

  def selectable_filter(model, methods)
    filters = methods.select { |step| step.name == :filterable }
    return if filters.empty?
    step = filters.first
    unless @parameter && filters.one? && args(step).size == 2
      fail_at(step, "expected one filterable field in a fragment query")
    end
    key = identifier(args(step).first)
    field = model.fields[key] || fail_at(step, "unknown filter field #{key}")
    options = keywords(args(step).last, step)
    fail_at(step, "expected at least two filter choices") if options.size < 2
    options.to_h do |token, value|
      fail_at(value, "invalid filter choice name") unless token.match?(/\A[a-z][a-z0-9_]*\z/)
      expression = if value.is_a?(Prism::NilNode)
        "_base"
      else
        "_base.filter(#{model.name}::fields().#{key}().eq(#{typed_literal(value, field.type)}))"
      end
      [token, [token.to_s.tr("_", " ").capitalize, expression]]
    end
  end

  # Only declared columns reach the generated match arms. The browser sends
  # an opaque choice, never a database identifier or an ordering expression.
  def selectable_order(model, methods)
    step = methods.find { |method| method.name == :sortable }
    return unless step
    unless @parameter && args(step).one? && methods.count { |m| %i[order sortable].include?(m.name) } == 1
      fail_at(step, "sortable requires a fragment query with no other ordering")
    end
    choices = {}
    keywords(args(step).first, step).each do |key, value|
      direction = identifier(value)
      unless %i[string integer nonnegative_integer].include?(model.fields[key]&.type) && %i[asc desc].include?(direction)
        fail_at(value, "expected a string or integer field with :asc or :desc")
      end
      column = search_column(model, key)
      [direction, direction == :asc ? :desc : :asc].each do |order|
        token = "#{key}_#{order}"
        label = "#{key.to_s.tr('_', ' ').capitalize} #{order == :asc ? 'ascending' : 'descending'}"
        choices[token] = [label, "#{model.name}::fields().#{column}().#{order}()"]
      end
    end
    choices
  end

  def choice_match(expression, choices)
    _, (_, fallback) = choices.first
    arms = choices.map { |token, (_, expr)| %Q("#{token}" => #{expr},) }
    <<~RUST
      match #{expression}.as_str() {
          #{arms.join("\n    ")}
          _ => #{fallback},
      };
    RUST
  end

  def choice_declaration(signal, target, choices)
    <<~RUST
      let #{signal} = signal(cx, || "#{choices.keys.first}".to_owned());
      let #{target} = #{choice_match("#{signal}.get()", choices)}
    RUST
  end

  def choice_control(signal, caption, choices, per_page)
    options = choices.map { |token, (label, _)| %Q(<option value="#{token}">"#{label}"</option>) }
    <<~RUST
      <label>"#{caption}"
          <select :value=$(#{signal}.get()) @change=$(|event: Event| {
              #{signal}.set(event.target.value);
              #{"_requested.set(1usize);" if per_page}
          })>
              #{options.join("\n        ")}
          </select>
      </label>
    RUST
  end

  def pagination_size(methods)
    step = methods.find { |method| method.name == :paginate }
    return unless step
    unless @parameter && step == methods.last && args(step).one? && methods.none? { |m| m.name == :limit }
      fail_at(step, "paginate must end a fragment query without limit")
    end
    options = keywords(args(step).first, step)
    size = options[:per_page]
    unless options.keys == [:per_page] && size.is_a?(Prism::IntegerNode) && (1..1_000_000).cover?(size.value)
      fail_at(step, "expected paginate(per_page: 1..1000000)")
    end
    methods.pop
    size.value
  end

  def paged_query(query, modifiers, size)
    <<~RUST
      let _requested = signal(&cx.keyed(#{@parameter}.as_str()), || 1usize);
      let (matches, _current, _pages) = fetch_page!(
          &mut db(cx), #{query}, |rows| rows#{modifiers}, _requested.get(), #{size}
      );
    RUST
  end

  def page_controls(model)
    <<~RUST
      <nav class="pagination" aria-label="#{model.table} pages">
          <button type="button" disabled=(_current == 1)
              @click=$(|_e: Event| _requested.set(_current - 1usize))>"Previous"</button>
          <span aria-live="polite">"Page " (_current) " of " (_pages)</span>
          <button type="button" disabled=(_current == _pages)
              @click=$(|_e: Event| _requested.set(_current + 1usize))>"Next"</button>
      </nav>
    RUST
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
    model, fetch, includes, per_page, bulk = relation(node.receiver)
    iteration = bulk ? "(_bulk_index, #{variable}) in matches.iter().enumerate()" : "#{variable} in &matches"
    content = with_record(model, variable, includes) { keyed_row(node, bulk) }
    <<~RUST
      #{fetch}
      if matches.is_empty() { <p>"No matching #{model.table.tr("_", " ")}."</p> }
      #[key(#{variable}.id)]
      for #{iteration} {
          let _#{variable}_id = #{variable}.id;
          #{content}
      }
      #{page_controls(model) if per_page}
    RUST
  end

  def with_record(model, variable, includes)
    previous = @record, @item, @includes
    @record, @item, @includes = model, variable, includes
    yield
  ensure
    @record, @item, @includes = previous
  end

  def keyed_row(node, bulk)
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
    %Q(<div class="record-row #{stem}-row" id=(format!("#{stem}-{}", #{@item}.id)) data-#{stem}-id=(#{@item}.id)>#{bulk_checkbox(bulk) if bulk}#{render(body(row))}</div>)
  end

  # Computations belong to the view. Only persisted fields enter the model
  # and participate in SQL, validation, and optimistic writes.
  def computed_value(node)
    name, type, label, *inputs = args(node)
    options = inputs.last.is_a?(Prism::KeywordHashNode) ? keywords(inputs.pop, node) : {}
    unless @item && !node.block && label.is_a?(Prism::StringNode) && inputs.any?
      fail_at(node, "expected a computed value with a label and record inputs in a row")
    end
    helper = identifier(name)
    output = {integer: "i64", boolean: "bool"}[identifier(type)]
    fail_at(node, "expected an integer or boolean result") unless output
    unless options.empty?
      unless output == "bool" && options.keys == [:warning] && options[:warning].is_a?(Prism::StringNode)
        fail_at(node, "expected a warning label on a boolean computed value")
      end
      badge = %Q(if _result_#{helper} { <span class="record-warning">#{literal(options[:warning])}</span> })
    end
    fail_at(node, "computed value shadows a stored field") if @record.fields.key?(helper)
    values = inputs.map do |input|
      unless field?(input, *@record.fields.keys) && @record.fields[input.name].type == :nonnegative_integer
        fail_at(input, "expected a stored 64-bit integer from the current row")
      end
      "#{@item}.#{input.name}"
    end
    @uses_computed = true
    <<~RUST
      let _result_#{helper}: #{output} = computed::#{helper}(#{values.join(", ")});
      <span class="computed-value" data-computed="#{helper}">
          #{literal(label)} " " <strong>(_result_#{helper}.to_string())</strong>
      </span>
      #{badge}
    RUST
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
