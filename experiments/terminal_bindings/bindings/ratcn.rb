# Ratcn's 0.30 backend is independent of the 0.29 tutorial adapter.
native_surface 'ratcn::Panel', version: '=0.1.1', features: ['crossterm'] do
  dependency 'ratatui', version: '=0.30.2'
  rust_items File.read(File.expand_path('../ratcn/search.rs', __dir__))

  operation :run, on: :class, args: [], yields: :session do |_, _, session, body|
    <<~RUST
      {
        use ratcn::runtime::Ratcn;
        use ratcn_panel::{Message as PanelMessage, State as PanelState};
        let result = ratatui::run(|terminal| -> std::io::Result<()> {
          let engine = Ratcn::new().focus(|state: &PanelState| &state.focus, PanelMessage::Focus);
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
        let mut invalid = None;
        let mut search = None;
        terminal.draw(|frame| {
          let area = frame.area();
          engine.render(frame, area, state, theme, |ctx| {
            let mut #{rows} = (ctx, area.rows(), std::collections::HashSet::<String>::new(), &mut invalid, &mut search);
            #{body}
          });
        })?;
        state.search = search;
        if let Some(reason) = invalid { return Err(std::io::Error::new(std::io::ErrorKind::InvalidInput, reason)); }
      }
    RUST
  end

  # Stable sibling IDs let Ratcn restore focus across redraws.
  component_row = lambda do |rows, id, register|
    <<~RUST
      {
        let id = #{id};
        if id.is_empty() || id == "quit" || !#{rows}.2.insert(id.clone()) {
          *#{rows}.3 = Some(format!("reserved, empty or duplicate control ID: {id:?}"));
        } else if let Some(area) = #{rows}.1.next() {
          #{register}
        }
      }
    RUST
  end

  operation :checkbox, on: :rows, args: [:string, :string, :bool], returns: :unit do |rows, (id, label, checked)|
    component_row.call(rows, id, <<~RUST)
      let checked = #{checked};
      #{rows}.0.component(id.clone(), ratcn::Checkbox::new(#{label})
        .checked(move |_| checked, move |_| PanelMessage::Activate(id.clone())), area);
    RUST
  end

  operation :button, on: :rows, args: [:string, :string], returns: :unit do |rows, (id, label)|
    component_row.call(rows, id, <<~RUST)
      #{rows}.0.component(id.clone(), ratcn::Button::new(#{label})
        .on_press(move || PanelMessage::Activate(id.clone())), area);
    RUST
  end

  operation :searchable, on: :rows, args: [:string, :string], returns: :unit do |rows, (id, choices)|
    <<~RUST
      if #{rows}.4.is_some() {
        *#{rows}.3 = Some(String::from("only one searchable list is supported"));
      } else {
        match ratcn_panel::searchable(#{rows}.0, &mut #{rows}.1, &mut #{rows}.2, #{id}, &(#{choices})) {
          Ok(frame) => *#{rows}.4 = Some(frame),
          Err(reason) => *#{rows}.3 = Some(reason),
        }
      }
    RUST
  end

  operation :unsupported_control, on: :rows, args: [:string], returns: :unit do |rows, (kind)|
    %(*#{rows}.3 = Some(format!("unsupported control kind: {}", #{kind})))
  end

  operation :text, on: :rows, args: [:string], returns: :unit do |rows, (label)|
    "if let Some(area) = #{rows}.1.next() { #{rows}.0.paint_widget(ratatui::widgets::Paragraph::new(#{label}), area); }"
  end

  operation :read_action, on: :session, args: [], returns: :string do |session, _|
    <<~RUST
      {
        use ratatui::crossterm::event::{self, Event, KeyCode, KeyEventKind, KeyModifiers};
        use ratcn::runtime::EventResult;
        match event::read()? {
          Event::Key(k) if k.kind == KeyEventKind::Press => {
            if k.code == KeyCode::Char('c') && k.modifiers.contains(KeyModifiers::CONTROL) {
              String::from("quit")
            } else {
              match #{session}.1.handle_event(Event::Key(k), &#{session}.2) {
                EventResult::Emit(message) => #{session}.2.dispatch(message),
                EventResult::Ignored if k.code == KeyCode::Esc && k.modifiers.is_empty() => #{session}.2.dispatch(PanelMessage::ClearSearch),
                EventResult::Ignored if k.code == KeyCode::Char('q') && k.modifiers.is_empty() => String::from("quit"),
                _ => String::new(),
              }
            }
          }
          _ => String::new(),
        }
      }
    RUST
  end
end
