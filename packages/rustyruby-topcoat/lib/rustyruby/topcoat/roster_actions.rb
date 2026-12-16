module RustyRuby::Topcoat::RosterActions
  private

  Rule = Data.define(:field, :message, :inputs)

  def register_roster_rule(model, entry, name)
    options = keywords(args(entry).last, entry)
    inputs = options[:inputs]
    message = options[:message]
    unless resource_model?(model) && !@roster_rules.key?(name) && args(entry).size == 2 &&
        options.keys.sort == %i[field inputs message] && inputs.is_a?(Prism::ArrayNode) &&
        inputs.elements.any? && message.is_a?(Prism::StringNode) && !message.unescaped.strip.empty?
      fail_at(entry, "expected a unique roster validation with field, inputs and message")
    end
    field = identifier(options[:field])
    keys = inputs.elements.map { |input| identifier(input) }
    unless ([field] + keys).all? { |key| %i[string nonnegative_integer].include?(model.fields[key]&.type) }
      fail_at(entry, "validation requires stored roster fields")
    end
    @roster_rules[name] = Rule.new(field, literal(message), keys)
    @uses_computed = true
  end

  def roster_validation(write)
    @roster_rules.map do |name, rule|
      inputs = rule.inputs.map { |key| write.values.fetch(key) }
      "if computed::#{name}(#{inputs.join(', ')}) { return Ok(#{rule.message}.into()); }"
    end.join("\n")
  end

  def invalid_attribute(key, error)
    checks = @roster_rules.values.select { |rule| rule.field == key }
    return if checks.empty?
    expression = checks.reverse_each.reduce('"false".to_owned()') do |fallback, rule|
      %Q(if #{error}.get() == #{rule.message}.to_owned() { "true".to_owned() } else { #{fallback} })
    end
    ":aria-invalid=$(#{expression})"
  end

  def roster_write?(write)
    resource_model?(write.model) && @roster_sql.key?(write.operation)
  end

  # The native database stores only resource fields. The standalone database
  # also maintains lowercase search columns in the same atomic write.
  def roster_procedure(name, write)
    create = write.operation == :create
    params = write.input.map { |field| "#{field}: String" }
    args = write.input.map(&:to_s)
    store_params = write.input.each_index.map { |i| "_edit_text_#{i}: String" }
    binds = write.input.each_index.map { |i| "#{field_var('submitted', i)}.to_owned()" }
    sql = @roster_sql.fetch(write.operation)
    unless @shared_roster || write.model.search.empty?
      columns = write.model.search.map { |field| %Q("search_#{field}") }
      binds.concat(write.model.search.map { |field| write.values.fetch(:"search_#{field}") })
      if create
        sql = sql.sub(") VALUES", ", #{columns.join(', ')}) VALUES").sub(/\)\z/, ", #{Array.new(columns.length, '?').join(', ')})")
      else
        sql = sql.sub(" WHERE ", ", #{columns.map { |c| "#{c} = ?" }.join(', ')} WHERE ")
      end
    end
    unless create
      type = @shared_roster ? "i64" : "u32"
      params.unshift("#{write.key}: #{type}")
      args.unshift(write.key.to_s)
      store_params.unshift("arg: #{type}")
      binds << "i64::from(arg)"
      write.input.each_index do |i|
        params << "_before_#{i}: String"
        args << "_before_#{i}"
        store_params << "_before_#{i}: String"
        binds << "_before_#{i}"
      end
    end
    <<~RUST
      #[procedure]
      async fn #{name}(cx: &Cx, #{params.join(", ")}) -> Result<String> {
          Ok(store_#{name}(&mut db(cx), #{args.join(", ")}).await?)
      }

      async fn store_#{name}(store: &mut Db, #{store_params.join(", ")}) -> toasty::Result<String> {
          #{edit_validation(write)}
          #{roster_validation(write)}
          let changed = toasty::sql::statement(#{rust_string(sql)})
              #{binds.map { |value| ".bind(#{value})" }.join("\n        ")}
              .exec(store).await?;
          if changed != 1 { return Ok("#{write.model.display_name} changed or was removed. Reload before saving.".into()); }
          Ok(String::new())
      }
    RUST
  end

  def roster_create_form(name, write, layout, submit)
    drafts = write.input.each_index.map { |i| "_new_#{i}" }
    fields = drafts.zip(write.input).map do |draft, key|
      label = layout.labels.fetch(key)
      mode = 'inputmode="numeric"' if write.model.fields[key].type == :nonnegative_integer
      <<~RUST
        <label>#{label}<input type="text" #{mode} #{invalid_attribute(key, "_new_error")} :value=$(#{draft}.get()) :disabled=$(_creating.get())
          @input=$(|e: Event| #{draft}.set(e.target.value))></label>
      RUST
    end
    reset = drafts.map { |draft| "#{draft}.set(\"\".to_owned());" }.join("\n")
    <<~RUST
      let _new_open = signal(cx, || false);
      let _creating = signal(cx, || false);
      let _new_error = signal(cx, String::new);
      #{drafts.map { |draft| "let #{draft} = signal(cx, String::new);" }.join("\n")}
      <button type="button" :hidden=$(_new_open.get()) @click=$(|_e: Event| {
          feedback.set("".to_owned());
          _new_open.set(true);
      })>"New #{write.model.noun}"</button>
      <div class="member-create" :hidden=$(!_new_open.get())>
          <form @submit=$(async |event: Event| {
              event.prevent_default();
              if !_creating.get() {
                  _creating.set(true);
                  let error = #{name}(#{drafts.map { |draft| "#{draft}.get()" }.join(", ")}).await;
                  _creating.set(false);
                  _new_error.set(error.clone());
                  if error.is_empty() {
                      #{reset}
                      _new_open.set(false);
                      feedback.set("#{write.model.display_name} added.".to_owned());
                      revision.increment();
                  }
              }
          })>
              #{layout.controls(write.input.zip(fields).to_h)}
              <button type="submit" :disabled=$(_creating.get())>#{submit}</button>
              <button type="button" :disabled=$(_creating.get()) @click=$(|_e: Event| {
                  #{reset}
                  _new_error.set("".to_owned());
                  _new_open.set(false);
              })>"Cancel"</button>
          </form>
          <p role="alert">$(_new_error.get())</p>
      </div>
    RUST
  end

  def delete_record(node)
    record, hash = args(node)
    options = keywords(hash, node)
    label = identifier(options[:label]) if options[:label]
    unless @parameter && @item && resource_model?(@record) && @roster_sql[:delete] &&
        !@delete_procedure && args(node).size == 2 && !node.block && options.size == 2 &&
        record.is_a?(Prism::LocalVariableReadNode) && record.name == @item &&
        options[:confirm].is_a?(Prism::TrueNode) && @record.fields[label]&.type == :string
      fail_at(node, "expected a declared, confirmed delete for the current roster member")
    end
    @mutating = true
    keys = @record.fields.keys.drop(1)
    type = @shared_roster ? "i64" : "u32"
    params = keys.map { |field| "before_#{field}: String" }.join(", ")
    @delete_procedure = <<~RUST
      #[procedure]
      async fn delete_#{@record.noun}(cx: &Cx, id: #{type}, #{params}) -> Result<String> {
          Ok(store_delete_#{@record.noun}(&mut db(cx), id, #{keys.map { |k| "before_#{k}" }.join(", ")}).await?)
      }

      async fn store_delete_#{@record.noun}(store: &mut Db, id: #{type}, #{params}) -> toasty::Result<String> {
          let changed = toasty::sql::statement(#{rust_string(@roster_sql.fetch(:delete))})
              .bind(i64::from(id))
              #{keys.map { |k| ".bind(before_#{k})" }.join("\n        ")}
              .exec(store).await?;
          if changed != 1 { return Ok("#{@record.display_name} changed or was removed. Reload before deleting.".into()); }
          Ok(String::new())
      }
    RUST
    snapshots = keys.map { |key| "_delete_#{key}" }
    <<~RUST
      #{keys.zip(snapshots).map { |key, snap| "let #{snap} = #{@item}.#{key}.to_string();" }.join("\n")}
      let _delete_scope = cx.keyed(format!("{:?}", (#{snapshots.map { |k| "&#{k}" }.join(", ")})));
      let _review = signal(&_delete_scope, || false);
      let _deleting = signal(&_delete_scope, || false);
      <button type="button" class="delete-member" :hidden=$(_review.get())
          @click=$(|_e: Event| { feedback.set("".to_owned()); _review.set(true); })>"Delete"</button>
      <div role="group" aria-label="Confirm deletion" class="delete-review" :hidden=$(!_review.get())>
          "Delete " <strong>(&#{@item}.#{label})</strong> " (#" (#{@item}.id) ")?"
          <button type="button" :disabled=$(_deleting.get()) @click=$(|_e: Event| _review.set(false))>"Cancel"</button>
          <button type="button" :disabled=$(_deleting.get()) @click=$(async |_e: Event| {
              if !_deleting.get() {
                  _deleting.set(true);
                  let error = delete_#{@record.noun}(_#{@item}_id, #{snapshots.map { |k| "#{k}.clone()" }.join(", ")}).await;
                  _deleting.set(false);
                  _review.set(false);
                  if error.is_empty() {
                      feedback.set("#{@record.display_name} deleted.".to_owned());
                      revision.increment();
                  } else { feedback.set(error); }
              }
          })>"Confirm delete"</button>
      </div>
    RUST
  end
end
