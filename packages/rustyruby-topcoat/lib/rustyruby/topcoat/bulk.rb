module RustyRuby::Topcoat::Bulk
  private

  def bulk_options(model, methods, size)
    steps = methods.select { |step| step.name == :bulk_toggle }
    return if steps.empty?
    step = steps.first
    unless !@bulk_procedure && steps.one? && size && size <= 64 && args(step).size == 2
      fail_at(step, "expected one bulk_toggle per fragment with a page size of 1..64")
    end
    key = identifier(args(step).first)
    options = keywords(args(step).last, step)
    label = identifier(options[:label]) if options[:label]
    unless model.fields[key]&.type == :boolean && model.fields[label]&.type == :string &&
        options.size == 3 && %i[on off].all? { |k| options[k].is_a?(Prism::StringNode) && !options[k].unescaped.strip.empty? }
      fail_at(step, "bulk_toggle needs a boolean field, a string label field, and on/off captions")
    end
    {key: key, label: label, on: literal(options[:on]), off: literal(options[:off]), name: "bulk_#{@fragment_name}"}
  end

  def bulk_procedure(bulk, query, modifiers, filter, sort, size)
    conditions = +""
    if filter
      conditions << "let _base = #{query};\nlet _filtered = #{choice_match('_filter', filter)}"
      query = "_filtered"
    end
    conditions << "let _order = #{choice_match('_sort', sort)}" if sort
    <<~RUST
      #[procedure]
      async fn #{bulk[:name]}(cx: &Cx, ids: Vec<u32>, mask: u64, value: bool,
          term: String, filter: String, sort: String, page: usize) -> Result<String> {
          Ok(store_#{bulk[:name]}(&mut db(cx), ids, mask, value, term, filter, sort, page).await?)
      }

      async fn store_#{bulk[:name]}(_store: &mut Db, _ids: Vec<u32>, _mask: u64, _value: bool,
          #{@parameter}: String, _filter: String, _sort: String, _page: usize) -> toasty::Result<String> {
          if _ids.is_empty() || _ids.len() > #{size} || _mask == 0 || _mask.checked_shr(_ids.len() as u32).unwrap_or(0) != 0 {
              return Ok("Select records on this page.".into());
          }
          let Some(_offset) = _page.checked_sub(1).and_then(|n| n.checked_mul(#{size})).filter(|n| *n <= i64::MAX as usize) else {
              return Ok("Invalid page.".into());
          };
          #{conditions}
          let mut _tx = _store.transaction().await?;
          let _rows = #{query}#{modifiers}.limit(#{size}).offset(_offset).exec(&mut _tx).await?;
          if !_rows.iter().map(|row| row.id).eq(_ids) {
              return Ok("The list changed. Review your selection and try again.".into());
          }
          for (index, mut row) in _rows.into_iter().enumerate() {
              if _mask & (1u64 << index) != 0 && row.#{bulk[:key]} != _value {
                  toasty::update!(row { #{bulk[:key]}: _value }).exec(&mut _tx).await?;
              }
          }
          _tx.commit().await?;
          Ok(String::new())
      }
    RUST
  end

  # Each bit corresponds to one stable ID in the displayed snapshot. A change
  # in query, page, ordering or membership gives the controls fresh signals.
  def bulk_toolbar(bulk, filter, sort)
    <<~RUST
      let visible_ids: Vec<u32> = matches.iter().map(|r| r.id).collect();
      let visible_count = visible_ids.len();
      let all_bits = 1u64.checked_shl(visible_count as u32).unwrap_or(0).wrapping_sub(1);
      let filter_key = #{filter ? "_filter.get()" : "String::new()"};
      let sort_key = #{sort ? "_sort.get()" : "String::new()"};
      let term = #{@parameter}.clone();
      let scope = cx.keyed(format!("{:?}", (&term, &filter_key, &sort_key, _current, &visible_ids, revision.get())));
      let selected = signal(&scope, || 0u64);
      let chosen = signal(&scope, || 0usize);
      let confirm = signal(&scope, || false);
      let desired = signal(&scope, || false);
      let applying = signal(&scope, || false);
      if !matches.is_empty() {
          <div class="bulk-actions">
              <label>
                  <input type="checkbox" :checked=$(selected.get() == all_bits) :disabled=$(confirm.get())
                      @change=$(|e: Event| {
                          if e.target.checked { selected.set(all_bits); chosen.set(visible_count); }
                          else { selected.set(0u64); chosen.set(0usize); }
                      })>
                  "Select page"
              </label>
              <span aria-live="polite">$(chosen.get()) " selected"</span>
              <button type="button" :disabled=$(if confirm.get() { true } else { selected.get() == 0u64 })
                  @click=$(|_e: Event| { desired.set(true); confirm.set(true); })>#{bulk[:on]}</button>
              <button type="button" :disabled=$(if confirm.get() { true } else { selected.get() == 0u64 })
                  @click=$(|_e: Event| { desired.set(false); confirm.set(true); })>#{bulk[:off]}</button>
          </div>
          <div class="bulk-confirm" role="group" aria-label="Confirm selection" :hidden=$(!confirm.get())>
              <strong :hidden=$(!desired.get())>#{bulk[:on]}</strong>
              <strong :hidden=$(desired.get())>#{bulk[:off]}</strong>
              " for " $(chosen.get()) " selected?"
              <ul>
                  #[key(entry.id)]
                  for (index, entry) in matches.iter().enumerate() {
                      let bit = 1u64 << index;
                      <li :hidden=$(selected.get() / bit % 2u64 == 0u64)>(&entry.#{bulk[:label]})</li>
                  }
              </ul>
              <button type="button" :disabled=$(applying.get()) @click=$(async |_e: Event| {
                  if !applying.get() {
                      applying.set(true);
                      let error = #{bulk[:name]}(visible_ids.clone(), selected.get(), desired.get(),
                          term.clone(), filter_key.clone(), sort_key.clone(), _current).await;
                      if error.is_empty() { feedback.set("Selection updated.".to_owned()); }
                      else { feedback.set(error); }
                      applying.set(false);
                      confirm.set(false);
                      selected.set(0u64);
                      chosen.set(0usize);
                      revision.increment();
                  }
              })>"Confirm"</button>
              <button type="button" :disabled=$(applying.get()) @click=$(|_e: Event| confirm.set(false))>"Cancel"</button>
          </div>
      }
    RUST
  end

  def bulk_checkbox(bulk)
    <<~RUST
      let bit = 1u64 << _bulk_index;
      <input type="checkbox" aria-label=(format!("Select {}", #{@item}.#{bulk[:label]}))
          :checked=$(selected.get() / bit % 2u64 == 1u64) :disabled=$(confirm.get())
          @change=$(|e: Event| {
              if e.target.checked { selected.set(selected.get() + bit); chosen.increment(); }
              else { selected.set(selected.get() - bit); chosen.decrement(); }
          })>
    RUST
  end
end
