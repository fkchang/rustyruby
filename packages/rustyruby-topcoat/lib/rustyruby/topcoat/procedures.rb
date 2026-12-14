module RustyRuby::Topcoat::Procedures
  Write = Data.define(:model, :operation, :key, :values, :input)
  private

  def register_procedure(name, node)
    params = keywords(args(node)[1], node)
    key, type = params.first
    statements = body(node)
    call = statements.first
    unless params.one? && statements.one? && call.is_a?(Prism::CallNode) && !call.block &&
        args(call).one? && key.match?(/\A[a-z][a-z_0-9]*\z/) && !%i[cx db].include?(key)
      fail_at(node, "expected one typed record procedure")
    end
    options = keywords(args(call).first, call)
    receiver = call.receiver
    if call.name == :create
      input = options.find { |_, v| argument?(v, key) }&.first
      expected = :String
    elsif call.name == :update && receiver.is_a?(Prism::CallNode) &&
        receiver.name == :find && args(receiver).one? && argument?(args(receiver).first, key) && !receiver.block
      receiver = receiver.receiver
      expected = :Integer
    else
      fail_at(call, "expected Model.create or Model.find(id).update")
    end
    model = @models[receiver.name] if receiver.is_a?(Prism::ConstantReadNode)
    fail_at(call, "unknown model") unless model
    fail_at(node, "expected #{expected} parameter") unless type.is_a?(Prism::ConstantReadNode) && type.name == expected
    if call.name == :create
      fail_at(call, "bind the argument to a string field") unless model.fields[input]&.type == :string
    end
    values = write_values(model, options, input, call)
    @procedures[name] = Write.new(model, call.name, key, values, input)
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
      if key == input
        values[key] = "submitted"
      else
        values[key] = typed_literal(value, field.type)
        if (limit = model.limits[key]) && (value.unescaped.strip.empty? || value.unescaped.size > limit)
          fail_at(value, "invalid #{key}")
        end
      end
      values[:"search_#{key}"] = "#{values[key]}.to_lowercase()" if key == model.search
    end
    values
  end

  def validation_limit(node, key)
    rules = keywords(args(node).last, node) if args(node).size == 2
    limit = rules && rules[:max_length]
    unless rules&.size == 2 && rules[:presence].is_a?(Prism::TrueNode) &&
        limit.is_a?(Prism::IntegerNode) && limit.value.positive?
      fail_at(node, "expected presence: true and a positive max_length on #{key}")
    end
    limit.value
  end

  def validation(write)
    limit = write.model.limits[write.input]
    return unless limit
    label = "#{write.model.stem} #{write.input}".tr("_", " ")
    <<~RUST
      if submitted.is_empty() { return Ok("Enter a #{label}.".into()); }
      if submitted.chars().count() > #{limit} { return Ok("Use #{limit} characters or fewer.".into()); }
    RUST
  end

  def procedure(name)
    write = @procedures.fetch(name)
    model = write.model.name
    type = write.input ? "String" : "u32"
    values = write.values.map { |key, value| "#{key}: #{value}" }.join(", ")
    checks = write.model.parents.filter_map do |key, parent|
      id = write.values[:"#{key}_id"]
      next unless id
      "if #{parent.name}::filter_by_id(#{id}).first().exec(store).await?.is_none() { return Ok(\"#{parent.name} not found.\".into()); }"
    end
    operation = if write.input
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
        toasty::update!(record { #{values} }).exec(store).await?;
      RUST
    end
    <<~RUST
      #[procedure]
      async fn #{name}(cx: &Cx, #{write.key}: #{type}) -> Result<String> {
          Ok(store_#{name}(&mut db(cx), #{write.key}).await?)
      }

      async fn store_#{name}(store: &mut Db, arg: #{type}) -> toasty::Result<String> {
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
      #{"let draft = signal(cx, String::new); let saving = signal(cx, || false);" if @form}
    RUST
  end

  def form_for(node)
    target = args(node).first
    name = target.unescaped.to_sym if target.is_a?(Prism::SymbolNode)
    write = @procedures[name]
    key = write&.key
    unless @parameter && !@item && !@form && args(node).one? && write&.operation == :create
      fail_at(node, "expected one create form per fragment")
    end
    fields = body(node)
    field, submit = fields
    unless fields.size == 2 && call?(field) && field.name == :text_field && !field.block &&
        args(field).size == 2 && args(field).first.is_a?(Prism::SymbolNode) &&
        args(field).first.unescaped.to_sym == key && args(field).last.is_a?(Prism::StringNode) &&
        call?(submit) && submit.name == :submit && !submit.block && args(submit).one? &&
        args(submit).first.is_a?(Prism::StringNode)
      fail_at(node, "expected text_field :#{key}, label followed by submit label")
    end
    @form = @mutating = true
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
          <label>#{literal(args(field).last)}
              <input type="text" :value=$(draft.get())
                  @input=$(|e: Event| draft.set(e.target.value))>
          </label>
          <button type="submit" :disabled=$(saving.get())>#{literal(args(submit).first)}</button>
      </form>
    RUST
  end

  def procedure_handler(call, event)
    write = @procedures.fetch(call.name)
    unless @parameter && @item && @record.name == write.model.name && event == :click && write.operation == :update &&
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
