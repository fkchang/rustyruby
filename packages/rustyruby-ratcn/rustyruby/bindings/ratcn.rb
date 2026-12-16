# Ratcn's 0.30 backend is independent of the 0.29 tutorial adapter.
native_surface 'ratcn::Panel', version: '=0.1.1', features: ['crossterm'] do
  dependency 'ratatui', version: '=0.30.2'
  rust_items %w[search.rs dialog.rs viewport.rs mouse.rs input.rs table.rs].map { |name| File.read(File.join(__dir__, name)) }.join("\n")

  operation :run, on: :class, args: [], yields: :session do |_, _, session, body|
    <<~RUST
      {
        use ratcn::runtime::{Ratcn, TabWrap};
        use ratcn_panel::{Message as PanelMessage, State as PanelState};
        let result = ratatui::run(|terminal| -> std::io::Result<()> {
          let _mouse_capture = ratcn_mouse::Capture::enable()?;
          let engine = Ratcn::new()
            .focus(|state: &PanelState| &state.focus, PanelMessage::Focus)
            .modals(|state: &PanelState| &state.modals)
            .tab_wrap(TabWrap::Wrap);
          let mut #{session} = (terminal, engine, PanelState::default(), ratcn::Theme::default_dark());
          #{body}
          Ok(())
        });
        if let Err(error) = result { eprintln!("panel: {error}"); std::process::exit(1); }
      }
    RUST
  end

  operation :draw, on: :session, args: [], yields: :rows do |session, _, rows, body|
    <<~RUST
      {
        let (terminal, engine, state, theme) = &mut #{session};
        let mut #{rows} = ratcn_viewport::Panel::default();
        #{body}
        if let Some(reason) = #{rows}.error.take() {
          return Err(std::io::Error::new(std::io::ErrorKind::InvalidInput, reason));
        }
        let mut invalid = None;
        let mut searches = std::collections::HashMap::new();
        terminal.draw(|frame| {
          let area = frame.area();
          if let Err(reason) = #{rows}.layout(area, state) {
            invalid = Some(reason);
            return;
          }
          engine.render(frame, area, state, theme, |ctx| {
            #{rows}.render(ctx, &mut searches, &mut invalid);
            ratcn_confirmation::render(ctx, area);
          });
        })?;
        state.finish_draw(searches);
        if let Some(reason) = invalid { return Err(std::io::Error::new(std::io::ErrorKind::InvalidInput, reason)); }
      }
    RUST
  end

  operation :table, on: :rows, args: [:string, :string, :string, :string], yields: :table_records do |rows, (id, headings, numeric, selected), records, body|
    <<~RUST
      {
        let mut #{records} = ratcn_table::Records::default();
        #{body}
        #{rows}.rows.push(ratcn_viewport::Row::Table(ratcn_table::Model::new(#{id}, #{headings}, #{numeric}, #{selected}, #{records})));
      }
    RUST
  end

  operation :start, on: :table_records, args: [:string], returns: :unit do |records, (id)|
    "#{records}.start(#{id});"
  end

  operation :cell, on: :table_records, args: [:string], returns: :unit do |records, (value)|
    "#{records}.cell(#{value});"
  end

  operation :table_choice, on: :session, args: [:string], returns: :string do |session, (id)|
    %(#{session}.2.table(&(#{id})).expect("active table").candidate.clone())
  end

  operation :register_confirmation, on: :session, args: [:string, :string, :string, :string], returns: :unit do |session, (id, trigger, title, description)|
    <<~RUST
      #{session}.2.register_confirmation(&(#{id}), #{trigger}, #{title}, #{description})
        .map_err(|reason| std::io::Error::new(std::io::ErrorKind::InvalidInput, reason))?;
    RUST
  end

  operation :confirmation_description, on: :session, args: [:string, :string], returns: :unit do |session, (id, description)|
    <<~RUST
      #{session}.2.confirmation_description(&(#{id}), #{description})
        .map_err(|reason| std::io::Error::new(std::io::ErrorKind::InvalidInput, reason))?;
    RUST
  end

  operation :input, on: :rows, args: [:string, :string, :string, :string], returns: :unit do |rows, (id, value, placeholder, submit)|
    "#{rows}.rows.push(ratcn_viewport::Row::Input(#{id}, #{value}, #{placeholder}, #{submit}));"
  end

  operation :textarea, on: :rows, args: [:string, :string, :string, :int], returns: :unit do |rows, (id, value, placeholder, height)|
    "#{rows}.rows.push(ratcn_viewport::Row::TextArea(#{id}, #{value}, #{placeholder}, #{height}));"
  end

  operation :input_value, on: :session, args: [:string], returns: :string do |session, (id)|
    "#{session}.2.field(&(#{id})).value()"
  end

  operation :checkbox, on: :rows, args: [:string, :string, :bool], returns: :unit do |rows, (id, label, checked)|
    "#{rows}.rows.push(ratcn_viewport::Row::Checkbox(#{id}, #{label}, #{checked}));"
  end

  operation :button, on: :rows, args: [:string, :string], returns: :unit do |rows, (id, label)|
    "#{rows}.rows.push(ratcn_viewport::Row::Button(#{id}, #{label}));"
  end

  render_search = lambda do |rows, id, disabled, choices|
    "#{rows}.rows.push(ratcn_viewport::Row::Search(#{id}, #{choices}, #{disabled}));"
  end

  operation :searchable, on: :rows, args: [:string, :string, :string], returns: :unit do |rows, (id, disabled, choices)|
    <<~RUST
      match ratcn_panel::literal_choices(&(#{choices})) {
        Ok(choices) => { #{render_search.call(rows, id, disabled, 'choices')} }
        Err(reason) => #{rows}.error = Some(reason),
      }
    RUST
  end

  operation :searchable_from, on: :rows, args: [:string, :string], yields: :choices do |rows, (id, disabled), choices, body|
    <<~RUST
      {
        let mut #{choices} = Vec::new();
        #{body}
        #{render_search.call(rows, id, disabled, choices)}
      }
    RUST
  end

  operation :choice, on: :choices, args: [:string, :string], returns: :unit do |choices, (id, label)|
    "#{choices}.push((#{id}, #{label}));"
  end

  operation :unsupported_control, on: :rows, args: [:string], returns: :unit do |rows, (kind)|
    %(#{rows}.error = Some(format!("unsupported control kind: {}", #{kind})))
  end

  operation :text, on: :rows, args: [:string], returns: :unit do |rows, (label)|
    "#{rows}.rows.push(ratcn_viewport::Row::Text(#{label}));"
  end

  operation :text_lines, on: :rows, args: [:string], returns: :unit do |rows, (label)|
    "#{rows}.rows.extend((#{label}).lines().map(|line| ratcn_viewport::Row::Text(line.to_owned())));"
  end

  operation :read_action, on: :session, args: [], returns: :string do |session, _|
    <<~RUST
      {
        use ratatui::crossterm::event::{self, Event, KeyCode, KeyEventKind, KeyModifiers};
        use ratcn::runtime::EventResult;
        match event::read()? {
          Event::Key(k) if k.kind == KeyEventKind::Press => {
            #{session}.2.pointer_pressed = false;
            if k.code == KeyCode::Char('c') && k.modifiers.contains(KeyModifiers::CONTROL) {
              String::from("quit")
            } else {
              match #{session}.1.handle_event(Event::Key(k), &#{session}.2) {
                EventResult::Emit(message) => #{session}.2.dispatch(message),
                _ if #{session}.2.modals.top().is_some() => String::new(),
                EventResult::Ignored if matches!(k.code, KeyCode::PageUp | KeyCode::PageDown) && k.modifiers.is_empty() => {
                  #{session}.2.viewport.page(k.code == KeyCode::PageDown);
                  String::new()
                }
                EventResult::Ignored if k.modifiers == KeyModifiers::ALT => {
                  if let KeyCode::Char(digit @ '1'..='9') = k.code {
                    #{session}.2.sort_focused_table((digit as usize) - ('1' as usize));
                  }
                  String::new()
                }
                EventResult::Ignored if k.code == KeyCode::Esc && k.modifiers.is_empty() => #{session}.2.clear_focused_search(),
                EventResult::Ignored if k.code == KeyCode::Char('q') && k.modifiers.is_empty() => String::from("quit"),
                _ => String::new(),
              }
            }
          }
          Event::Mouse(mouse) => ratcn_mouse::route(&mut #{session}.1, &mut #{session}.2, mouse),
          Event::Resize(..) => {
            #{session}.2.pointer_pressed = false;
            String::new()
          }
          _ => String::new(),
        }
      }
    RUST
  end
end
