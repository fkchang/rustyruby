# Ratcn's 0.30 backend is independent of the 0.29 tutorial adapter.
native_surface 'ratcn::Panel', version: '=0.1.1' do
  dependency 'ratatui', version: '=0.30.2'

  operation :run, on: :class, args: [], yields: :session do |_, _, session, body|
    <<~RUST
      {
        use ratcn::runtime::{FocusState, Ratcn};
        enum PanelMessage { Focus(FocusState), Activate(String) }
        let result = ratatui::run(|terminal| -> std::io::Result<()> {
          let engine = Ratcn::new().focus(|focus: &FocusState| focus, PanelMessage::Focus);
          let mut #{session} = (terminal, engine, FocusState::default(), ratcn::Theme::default_dark());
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
        let (terminal, engine, focus, theme) = &mut #{session};
        let mut invalid = None;
        terminal.draw(|frame| {
          let area = frame.area();
          engine.render(frame, area, focus, theme, |ctx| {
            let mut #{rows} = (ctx, area.rows(), std::collections::HashSet::<String>::new(), &mut invalid);
            #{body}
          });
        })?;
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
        use ratcn::runtime::{EventResult, KeyCode as Key};
        match event::read()? {
          Event::Key(k) if k.kind == KeyEventKind::Press => {
            let input = match k.code {
              KeyCode::Tab => Some(Key::Tab), KeyCode::BackTab => Some(Key::BackTab),
              KeyCode::Enter => Some(Key::Enter), KeyCode::Char(' ') => Some(Key::Char(' ')),
              _ => None,
            };
            if let Some(key) = input {
              match #{session}.1.handle_event(key, &#{session}.2) {
                EventResult::Emit(PanelMessage::Activate(id)) => id,
                EventResult::Emit(PanelMessage::Focus(next)) => { #{session}.2 = next; String::new() }
                _ => String::new(),
              }
            } else if k.code == KeyCode::Char('q') || (k.code == KeyCode::Char('c') && k.modifiers.contains(KeyModifiers::CONTROL)) {
              String::from("quit")
            } else { String::new() }
          }
          _ => String::new(),
        }
      }
    RUST
  end
end
