require_relative "roster_actions"

module RustyRuby::Topcoat::Procedures
  include RustyRuby::Topcoat::RosterActions
  Write = Data.define(:model, :operation, :key, :values, :input) do
    def edit? = operation == :update && !input.nil?
  end

  private

  def register_procedure(name, node)
    params = keywords(args(node)[1], node)
    key, type = params.first
    statements = body(node)
    call = statements.first
    unless params.any? && statements.one? && call.is_a?(Prism::CallNode) && !call.block &&
        args(call).one? && key.match?(/\A[a-z][a-z_0-9]*\z/) && !%i[cx db].include?(key)
      fail_at(node, "expected one typed record procedure")
    end
    options = keywords(args(call).first, call)
    receiver = call.receiver
    if call.name == :create && @roster_sql[:create] && receiver.is_a?(Prism::ConstantReadNode) && receiver.name == :CrewMember
      input = edit_fields(params, options, call)
      expected = :String
    elsif call.name == :create && params.one?
      input = options.find { |_, v| argument?(v, key) }&.first
      expected = :String
    elsif call.name == :update && receiver.is_a?(Prism::CallNode) &&
        receiver.name == :find && args(receiver).one? && argument?(args(receiver).first, key) && !receiver.block
      receiver = receiver.receiver
      expected = :Integer
      input = edit_fields(params.drop(1).to_h, options, call) if params.size > 1
    else
      fail_at(call, "expected Model.create or Model.find(id).update")
    end
    model = @models[receiver.name] if receiver.is_a?(Prism::ConstantReadNode)
    fail_at(call, "unknown model") unless model
    fail_at(node, "expected #{expected} parameter") unless type.is_a?(Prism::ConstantReadNode) && type.name == expected
    if call.name == :create && !input.is_a?(Array)
      fail_at(call, "bind the argument to a string field") unless model.fields[input]&.type == :string
    end
    if input.is_a?(Array)
      input.each do |field|
        unless %i[string nonnegative_integer].include?(model.fields[field]&.type)
          fail_at(call, "expected an editable text or nonnegative integer field")
        end
      end
    end
    if model.name == :CrewMember && (@shared_roster || @roster_sql.any?)
      allowed = @roster_sql.empty? ? [:update] : @roster_sql.keys
      unless allowed.include?(call.name) && input == model.fields.keys.drop(1)
        fail_at(call, "roster writes require a declared action and all fields in order")
      end
    end
    values = write_values(model, options, input, call)
    @procedures[name] = Write.new(model, call.name, key, values, input)
  end

  def edit_fields(fields, options, call)
    unless options.keys == fields.keys && fields.all? { |key, type|
      type.is_a?(Prism::ConstantReadNode) && type.name == :String &&
        argument?(options[key], key) && !%i[cx db].include?(key)
    }
      fail_at(call, "bind each String argument to its matching update field")
    end
    fields.keys
  end

  def field_var(base, index)
    index.zero? ? base : "#{base}_#{index}"
  end

  def argument?(node, key)
    call?(node) && node.name == key && args(node).empty? && !node.block
  end

  def write_values(model, options, input, call)
    fields = model.fields.reject { |k, _| k == :id }
    fail_at(call, "unknown or immutable field") unless (options.keys - fields.keys).empty?
    values = {}
    fields.each do |key, field|
      next if call.name == :update && !options.key?(key)
      value = options[key] || field.default
      fail_at(call, "missing #{key}") unless value
      if (index = Array(input).index(key))
        values[key] = field_var("submitted", index)
      else
        values[key] = typed_literal(value, field.type)
        limit = model.limits[key]
        if model.limits.key?(key) && (value.unescaped.strip.empty? || (limit && value.unescaped.size > limit))
          fail_at(value, "invalid #{key}")
        end
      end
      values[:"search_#{key}"] = "#{values[key]}.to_lowercase()" if model.search.include?(key)
    end
    values
  end

  def validation_limit(node, key)
    rules = keywords(args(node).last, node) if args(node).size == 2
    return nil if rules&.keys == [:presence] && rules[:presence].is_a?(Prism::TrueNode)
    limit = rules && rules[:max_length]
    unless rules&.size == 2 && rules[:presence].is_a?(Prism::TrueNode) &&
        limit.is_a?(Prism::IntegerNode) && limit.value.positive?
      fail_at(node, "expected presence: true and a positive max_length on #{key}")
    end
    limit.value
  end

  def validation(write, key = write.input, variable = "submitted")
    return unless write.model.limits.key?(key)
    limit = write.model.limits[key]
    message = limit ? "Enter a #{write.model.stem.tr('_', ' ')} #{key}." : "#{key.capitalize} is required."
    checks = %Q(if #{variable}.is_empty() { return Ok("#{message}".into()); })
    if limit
      checks << %Q( if #{variable}.chars().count() > #{limit} { return Ok("Use #{limit} characters or fewer.".into()); })
    end
    checks
  end

  def edit_validation(write)
    write.input.each_with_index.map do |key, index|
      variable = field_var("submitted", index)
      text = "_edit_text_#{index}.trim()"
      if write.model.fields[key].type == :nonnegative_integer
        <<~RUST
          let #{variable} = #{text};
          let Some(#{variable}) = #{variable}.parse::<i64>().ok().filter(|v| *v >= 0 && v.to_string() == #{variable}) else {
              return Ok("#{key.capitalize} must be a nonnegative whole number.".into());
          };
        RUST
      else
        "let #{variable} = #{text}; #{validation(write, key, variable)}"
      end
    end.join("\n")
  end

  def procedure(name)
    write = @procedures.fetch(name)
    return roster_procedure(name, write) if roster_write?(write)
    model = write.model.name
    create = write.operation == :create
    type = create ? "String" : "u32"
    type = "i64" if @shared_roster
    inputs = write.edit? ? write.input : []
    field_param = inputs.map { |key| ", #{key}: String" }.join
    store_param = inputs.each_index.map { |i| ", _edit_text_#{i}: String" }.join
    field_arg = inputs.map { |key| ", #{key}" }.join
    if @shared_roster
      before = inputs.each_index.map { |i| "_before_#{i}" }
      baseline_params = before.map { |arg| ", #{arg}: String" }.join
      field_param << baseline_params
      field_arg << ", #{before.join(', ')}"
      store_param << baseline_params
    end
    values = write.values.map { |key, value| "#{key}: #{value}" }.join(", ")
    checks = write.model.parents.filter_map do |key, parent|
      id = write.values[:"#{key}_id"]
      next unless id
      "if #{parent.name}::filter_by_id(#{id}).first().exec(store).await?.is_none() { return Ok(\"#{parent.name} not found.\".into()); }"
    end
    operation = if @shared_roster
      after = inputs.each_index.map { |i| "#{field_var('submitted', i)}.to_owned().into()" }
      <<~RUST
        #{edit_validation(write)}
        if !save_shared_member(store, arg, [#{before.join(', ')}], [#{after.join(', ')}]).await? {
            return Ok("Crew member changed or was removed. Reload before saving.".into());
        }
      RUST
    elsif create
      <<~RUST
        let submitted = arg.trim();
        #{validation(write)}
        toasty::create!(#{model} { #{values} }).exec(store).await?;
      RUST
    else
      <<~RUST
        let Some(mut record) = #{model}::filter_by_id(arg).first().exec(store).await? else {
            return Ok("#{model} not found.".into());
        };
        #{edit_validation(write) if write.edit?}
        toasty::update!(record { #{values} }).exec(store).await?;
      RUST
    end
    <<~RUST
      #[procedure]
      async fn #{name}(cx: &Cx, #{write.key}: #{type}#{field_param}) -> Result<String> {
          Ok(store_#{name}(&mut db(cx), #{write.key}#{field_arg}).await?)
      }

      async fn store_#{name}(store: &mut Db, arg: #{type}#{store_param}) -> toasty::Result<String> {
          #{checks.join("\n")}
          #{operation}
          Ok(String::new())
      }
    RUST
  end

  def mutation_signals
    return unless @mutating
    <<~RUST
      let revision = signal(cx, || 0i32);
      let _ = revision.get();
      let feedback = signal(cx, String::new);
      #{"let draft = signal(cx, String::new); let saving = signal(cx, || false);" if @form == true}
    RUST
  end

  def form_for(node)
    target = args(node).first
    name = target.unescaped.to_sym if target.is_a?(Prism::SymbolNode)
    write = @procedures[name]
    if write&.operation == :create && roster_write?(write)
      fail_at(node, "expected one roster form per fragment") unless @parameter && !@item && !@form && args(node).one?
      @mutating = true
      @form = :roster
      return roster_create_form(name, write, *form_labels(node, write.input))
    end
    if write&.edit?
      check_edit_record(node, write)
      label, submit = form_labels(node, write.input)
      @mutating = true
      return edit_form(name, write, label, submit)
    end
    unless @parameter && !@item && !@form && args(node).one? && write&.operation == :create
      fail_at(node, "expected one create form per fragment")
    end
    @form = @mutating = true
    labels, submit = form_labels(node, write.key)
    create_form(name, write, labels.first, submit)
  end

  def check_edit_record(node, write)
    options = keywords(args(node)[1], node) if args(node).size == 2
    record = options && options[:record]
    unless @parameter && @item && @record.name == write.model.name && options&.keys == [:record] &&
        record.is_a?(Prism::LocalVariableReadNode) && record.name == @item
      fail_at(node, "edit form requires a matching record in a keyed fragment loop")
    end
  end

  def form_labels(node, keys)
    fields = body(node).dup
    submit = fields.pop
    unless fields.size == Array(keys).size && call?(submit) && submit.name == :submit && !submit.block &&
        args(submit).one? && args(submit).first.is_a?(Prism::StringNode)
      fail_at(node, "expected one text_field per argument followed by submit")
    end
    labels = fields.zip(Array(keys)).map do |field, key|
      unless call?(field) && field.name == :text_field && !field.block && args(field).size == 2 &&
          args(field).first.is_a?(Prism::SymbolNode) && args(field).first.unescaped.to_sym == key &&
          args(field).last.is_a?(Prism::StringNode)
        fail_at(field, "expected text_field :#{key}, label")
      end
      literal(args(field).last)
    end
    [labels, literal(args(submit).first)]
  end

  def create_form(name, write, label, submit)
    <<~RUST
      <form @submit=$(async |event: Event| {
          event.prevent_default();
          if !saving.get() {
              saving.set(true);
              let submitted = draft.get();
              let error = #{name}(submitted.clone()).await;
              saving.set(false);
              if error.is_empty() {
                  if draft.get() == submitted { draft.set("".to_owned()); }
                  feedback.set("#{write.model.name} added.".to_owned());
                  revision.increment();
              } else {
                  feedback.set(error);
              }
          }
      })>
          <label>#{label}
              <input type="text" :value=$(draft.get())
                  @input=$(|e: Event| draft.set(e.target.value))>
          </label>
          <button type="submit" :disabled=$(saving.get())>#{submit}</button>
      </form>
    RUST
  end

  def edit_form(name, write, labels, submit)
    declarations, values, resets, inputs, arguments = write.input.each_with_index.map do |key, index|
      original = field_var("original", index)
      draft = field_var("edit_value", index)
      numeric = write.model.fields[key].type == :nonnegative_integer
      [
        "let #{original} = #{@item}.#{key}.#{numeric ? 'to_string' : 'clone'}(); let #{draft} = signal(cx, String::new);",
        %Q(<span class="value-#{key}">(&#{@item}.#{key})</span>),
        "#{draft}.set(#{original}.clone());",
        %Q(<label>#{labels[index]}<input type="text" #{'inputmode="numeric"' if numeric} #{invalid_attribute(key, "edit_error") if roster_write?(write)} :value=$(#{draft}.get()) :disabled=$(pending.get()) @input=$(|e: Event| #{draft}.set(e.target.value))></label>),
        "#{draft}.get()"
      ]
    end.transpose
    if @shared_roster || roster_write?(write)
      write.input.each_index do |i|
        declarations << "let baseline_#{i} = signal(cx, String::new);"
        resets << "baseline_#{i}.set(#{field_var('original', i)}.clone());"
        arguments << "baseline_#{i}.get()"
      end
    end
    <<~RUST
      #{declarations.join("\n")}
      let editing = signal(cx, || false);
      let edit_error = signal(cx, String::new);
      let pending = signal(cx, || false);
      <div class="record-display" :hidden=$(editing.get())>
          #{values.join("\n")}
          <button type="button" @click=$(|_e: Event| {
              feedback.set("".to_owned());
              #{resets.join("\n")}
              edit_error.set("".to_owned());
              editing.set(true);
          })>"Edit"</button>
      </div>
      <div class="record-edit" :hidden=$(!editing.get())>
          <form @submit=$(async |event: Event| {
              event.prevent_default();
              if !pending.get() {
                  pending.set(true);
                  let error = #{name}(_#{@item}_id, #{arguments.join(", ")}).await;
                  pending.set(false);
                  if error.is_empty() {
                      editing.set(false);
                      feedback.set("Changes saved.".to_owned());
                      revision.increment();
                  } else {
                      edit_error.set(error);
                  }
              }
          })>
              #{inputs.join("\n")}
              <button type="submit" :disabled=$(pending.get())>#{submit}</button>
              <button type="button" :disabled=$(pending.get()) @click=$(|_e: Event| {
                  editing.set(false);
                  edit_error.set("".to_owned());
              })>"Cancel"</button>
          </form>
          <p role="alert">$(edit_error.get())</p>
      </div>
    RUST
  end

  def procedure_handler(call, event)
    write = @procedures.fetch(call.name)
    unless @parameter && @item && @record.name == write.model.name && event == :click && write.operation == :update && !write.edit? &&
        !call.block && args(call).one? && field?(args(call).first, :id)
      fail_at(call, "expected a row click with a matching update procedure and record.id")
    end
    @mutating = true
    <<~RUST
      @click=$(async |_e: Event| {
          let error = #{call.name}(_#{@item}_id).await;
          if error.is_empty() { revision.increment(); }
          feedback.set(error);
      })
    RUST
  end
end
