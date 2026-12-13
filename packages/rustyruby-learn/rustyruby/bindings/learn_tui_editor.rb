# Thin native widget/input adapter. Compiled Ruby owns focus, dirty, and job policy.
extend_surface 'base64::LearnWorkspace' do
  operation :valid64, on: :class, args: [:string], returns: :bool do |_receiver, args|
    <<~RUST.strip
      {
        use base64::Engine as _;
        let encoded = #{args[0]};
        encoded.len() <= 87_384 &&
          base64::engine::general_purpose::STANDARD.decode(&encoded).ok()
            .is_some_and(|bytes| bytes.len() <= 65_536 && String::from_utf8(bytes).is_ok())
      }
    RUST
  end

  operation :decode64, on: :class, args: [:string], returns: :string do |_receiver, args|
    <<~RUST.strip
      {
        use base64::Engine as _;
        base64::engine::general_purpose::STANDARD.decode(#{args[0]})
          .ok().and_then(|bytes| String::from_utf8(bytes).ok()).unwrap_or_default()
      }
    RUST
  end
end

extend_surface 'ratatui::UI' do
  dependency 'edtui', version: '=0.9.9', default_features: false, features: ['syntax-highlighting']
  rust_items <<~RUST
    mod r2r_learn_tui {
      pub struct InputEvent {
        pub name: String,
        pub key: Option<ratatui::crossterm::event::KeyEvent>,
        pub paste: Option<String>,
      }
      pub struct Editor {
        pub state: edtui::EditorState,
        pub handler: edtui::EditorEventHandler,
        pub original: String,
        pub initial: String,
      }
      pub struct PasteGuard;
      impl Drop for PasteGuard {
        fn drop(&mut self) {
          let _ = ratatui::crossterm::execute!(
            std::io::stderr(), ratatui::crossterm::event::DisableBracketedPaste);
        }
      }
    }
  RUST

  operation :paste_guard, on: :class, args: [], returns: :paste_guard do |_receiver, _args|
    <<~RUST.strip
      {
        ratatui::crossterm::execute!(std::io::stderr(),
          ratatui::crossterm::event::EnableBracketedPaste).expect("enable bracketed paste");
        r2r_learn_tui::PasteGuard
      }
    RUST
  end

  operation :poll_editor_event, on: :terminal, args: [:int], returns: :learn_event do |_terminal, args|
    <<~RUST.strip
      {
        use ratatui::crossterm::event::{self, Event, KeyCode, KeyEventKind, KeyModifiers};
        let duration = std::time::Duration::from_millis(u64::try_from(#{args[0]}).unwrap_or(80));
        loop {
          if !event::poll(duration)? {
            break r2r_learn_tui::InputEvent { name: String::from("tick"), key: None, paste: None };
          }
          match event::read()? {
            Event::Resize(_, _) => break r2r_learn_tui::InputEvent {
              name: String::from("resize"), key: None, paste: None },
            Event::Paste(text) => break r2r_learn_tui::InputEvent {
              name: String::from("paste"), key: None, paste: Some(text) },
            Event::Key(key) if key.kind == KeyEventKind::Press => {
              let name = if key.modifiers.contains(KeyModifiers::CONTROL) {
                match key.code {
                  KeyCode::Char(ch) => format!("ctrl-{ch}"),
                  _ => String::from("ctrl-key"),
                }
              } else {
                match key.code {
                  KeyCode::Char(ch) => ch.to_string(),
                  KeyCode::Up => String::from("up"),
                  KeyCode::Down => String::from("down"),
                  KeyCode::Left => String::from("left"),
                  KeyCode::Right => String::from("right"),
                  KeyCode::Tab | KeyCode::BackTab => String::from("tab"),
                  KeyCode::Enter => String::from("enter"),
                  KeyCode::Esc => String::from("esc"),
                  KeyCode::Backspace => String::from("backspace"),
                  KeyCode::Delete => String::from("delete"),
                  KeyCode::Home => String::from("home"),
                  KeyCode::End => String::from("end"),
                  KeyCode::PageUp => String::from("pageup"),
                  KeyCode::PageDown => String::from("pagedown"),
                  other => format!("key-{other:?}").to_lowercase(),
                }
              };
              break r2r_learn_tui::InputEvent { name, key: Some(key), paste: None };
            }
            _ => continue,
          }
        }
      }
    RUST
  end

  operation :name, on: :learn_event, args: [], returns: :string do |event, _args|
    "#{event}.name.clone()"
  end

  operation :editor, on: :class, args: [:string], returns: :editor do |_receiver, args|
    <<~RUST.strip
      {
        let source = #{args[0]};
        let mut state = edtui::EditorState::new(edtui::Lines::from(source.as_str()));
        state.mode = edtui::EditorMode::Insert;
        let initial: String = state.lines.clone().into();
        std::rc::Rc::new(std::cell::RefCell::new(r2r_learn_tui::Editor {
          state, handler: edtui::EditorEventHandler::default(), original: source, initial,
        }))
      }
    RUST
  end

  operation :editor_replace, on: :editor, args: [:string], returns: :unit do |editor, args|
    <<~RUST.strip
      {
        let source = #{args[0]};
        let mut state = edtui::EditorState::new(edtui::Lines::from(source.as_str()));
        state.mode = edtui::EditorMode::Insert;
        let initial: String = state.lines.clone().into();
        *#{editor}.borrow_mut() = r2r_learn_tui::Editor {
          state, handler: edtui::EditorEventHandler::default(), original: source, initial,
        };
      }
    RUST
  end

  operation :editor_text, on: :editor, args: [], returns: :string do |editor, _args|
    <<~RUST.strip
      {
        let value = #{editor}.borrow();
        let current: String = value.state.lines.clone().into();
        if current == value.initial { value.original.clone() } else { current }
      }
    RUST
  end

  operation :editor_input, on: :editor, args: [:learn_event], returns: :string do |editor, args|
    <<~RUST.strip
      {
        let event = #{args[0]};
        let mut value = #{editor}.borrow_mut();
        let before = value.state.clone();
        let editor = &mut *value;
        if let Some(key) = event.key {
          if key.code == ratatui::crossterm::event::KeyCode::Delete {
            use edtui::actions::{Execute, RemoveChar};
            RemoveChar(1).execute(&mut editor.state);
          } else {
            editor.handler.on_key_event(key, &mut editor.state);
          }
          editor.state.mode = edtui::EditorMode::Insert;
        } else if let Some(text) = event.paste {
          // edtui's Vim Paste appends after the cursor, even in Insert mode.
          // Bracketed paste should behave like typing at the caret.
          use edtui::actions::{Execute, InsertChar};
          for ch in text.replace("\r\n", "\n").chars() {
            InsertChar(ch).execute(&mut editor.state);
          }
        }
        let current: String = editor.state.lines.clone().into();
        if current.len() > 65_536 {
          editor.state = before;
          String::from("Source limit is 65,536 bytes")
        } else { String::new() }
      }
    RUST
  end

  operation :render_editor, on: :frame, args: [:editor, :area, :bool], returns: :unit do |frame, args|
    editor, area, focused = args
    <<~RUST.strip
      {
        let mut value = #{editor}.borrow_mut();
        let background = ratatui::style::Color::Rgb(40, 40, 40);
        let foreground = ratatui::style::Color::Rgb(235, 219, 178);
        let theme = edtui::EditorTheme::default()
          .base(ratatui::style::Style::default().fg(foreground).bg(background))
          .hide_status_line();
        let theme = if #{focused} {
          theme.cursor_style(ratatui::style::Style::default().fg(background).bg(foreground))
        } else {
          theme.cursor_style(ratatui::style::Style::default())
        };
        let syntax = edtui::SyntaxHighlighter::new("gruvbox-dark", "rb");
        let view = edtui::EditorView::new(&mut value.state)
          .theme(theme).wrap(true).tab_width(2).syntax_highlighter(Some(syntax));
        #{frame}.render_widget(view, #{area});
      }
    RUST
  end
end
