# A minimal keyboard button implemented with Ratatui's Paragraph widget.
native_surface 'ratatui::PlainPanel', version: '=0.30.2' do
  operation :run, on: :class, args: [], yields: :session do |_, _, session, body|
    <<~RUST
      {
        let result = ratatui::run(|terminal| -> std::io::Result<()> {
          let mut #{session} = (terminal, Vec::<String>::new(), 0usize);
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
        let (terminal, ids, focus) = &mut #{session};
        ids.clear();
        let mut invalid = None;
        terminal.draw(|frame| {
          let area = frame.area();
          let mut #{rows} = (frame, area.rows(), &mut *ids, *focus, &mut invalid);
          #{body}
        })?;
        if let Some(kind) = invalid { return Err(std::io::Error::new(std::io::ErrorKind::InvalidInput, kind)); }
        *focus = (*focus).min(ids.len().saturating_sub(1));
      }
    RUST
  end

  operation :button, on: :rows, args: [:string, :string], returns: :unit do |rows, (id, label)|
    <<~RUST
      {
        let id = #{id};
        if #{rows}.2.contains(&id) {
          *#{rows}.4 = Some(format!("duplicate control ID: {id}"));
        } else if let Some(area) = #{rows}.1.next() {
          let marker = if #{rows}.2.len() == #{rows}.3 { ">" } else { " " };
          #{rows}.2.push(id);
          #{rows}.0.render_widget(ratatui::widgets::Paragraph::new(format!("{marker} [ {} ]", #{label})), area);
        }
      }
    RUST
  end

  operation :text, on: :rows, args: [:string], returns: :unit do |rows, (label)|
    "if let Some(area) = #{rows}.1.next() { #{rows}.0.render_widget(ratatui::widgets::Paragraph::new(#{label}), area); }"
  end
  operation :unsupported_control, on: :rows, args: [:string], returns: :unit do |rows, (kind)|
    %(*#{rows}.4 = Some(format!("unsupported control kind: {}", #{kind})))
  end
  operation :read_action, on: :session, args: [], returns: :string do |session, _|
    <<~RUST
      {
        use ratatui::crossterm::event::{self, Event, KeyCode, KeyEventKind, KeyModifiers};
        let ids = &#{session}.1;
        let focus = &mut #{session}.2;
        let mut action = String::new();
        if let Event::Key(k) = event::read()? {
          if k.kind == KeyEventKind::Press {
            match k.code {
              KeyCode::Enter | KeyCode::Char(' ') => action = ids.get(*focus).cloned().unwrap_or_default(),
              KeyCode::Tab if !ids.is_empty() => *focus = (*focus + 1) % ids.len(),
              KeyCode::BackTab if !ids.is_empty() => *focus = (*focus + ids.len() - 1) % ids.len(),
              KeyCode::Char('q') => action = "quit".into(),
              KeyCode::Char('c') if k.modifiers.contains(KeyModifiers::CONTROL) => action = "quit".into(),
              _ => {}
            }
          }
        }
        action
      }
    RUST
  end
end
