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
        pub last_kill: String,
      }
      #[derive(Default)]
      pub struct Preview {
        pub lines: Vec<ratatui::text::Line<'static>>,
        pub map: crate::r2r_learn_workspace::LineMap,
      }
      pub fn linked_style() -> ratatui::style::Style {
        use ratatui::style::{Color, Modifier, Style};
        Style::default().fg(Color::Rgb(245, 241, 222)).bg(Color::Rgb(13, 68, 73))
          .add_modifier(Modifier::BOLD)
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

  operation :clear_screen, on: :terminal, args: [], returns: :unit do |terminal, _args|
    "#{terminal}.clear()?"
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
          last_kill: String::new(),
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
          last_kill: String::new(),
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
          use edtui::actions::{DeleteChar, Execute, InsertChar, MoveBackward, MoveDown,
            MoveForward, MoveToEndOfLine, MoveToStartOfLine, MoveUp, RemoveChar};
          use ratatui::crossterm::event::{KeyCode, KeyModifiers};
          if key.modifiers.contains(KeyModifiers::CONTROL) {
            let row = editor.state.lines.get(edtui::RowIndex::new(editor.state.cursor.row))
              .cloned().unwrap_or_default();
            let col = editor.state.cursor.col.min(row.len());
            match key.code {
              KeyCode::Char('a' | 'A') => MoveToStartOfLine().execute(&mut editor.state),
              KeyCode::Char('e' | 'E') => MoveToEndOfLine().execute(&mut editor.state),
              KeyCode::Char('b' | 'B') => MoveBackward(1).execute(&mut editor.state),
              KeyCode::Char('f' | 'F') => MoveForward(1).execute(&mut editor.state),
              KeyCode::Char('p' | 'P') => MoveUp(1).execute(&mut editor.state),
              KeyCode::Char('n' | 'N') => MoveDown(1).execute(&mut editor.state),
              KeyCode::Char('d' | 'D') => {
                RemoveChar(1).execute(&mut editor.state);
                editor.state.cursor.col = col.min(editor.state.lines
                  .len_col(editor.state.cursor.row).unwrap_or_default());
              }
              KeyCode::Char('k' | 'K') => {
                if col < row.len() {
                  editor.last_kill = row[col..].iter().collect();
                  RemoveChar(row.len() - col).execute(&mut editor.state);
                  editor.state.cursor.col = col;
                }
              }
              KeyCode::Char('u' | 'U') => {
                if col > 0 {
                  editor.last_kill = row[..col].iter().collect();
                  DeleteChar(col).execute(&mut editor.state);
                }
              }
              KeyCode::Char('w' | 'W') => {
                let mut start = col;
                while start > 0 && row[start - 1].is_whitespace() { start -= 1; }
                while start > 0 && !row[start - 1].is_whitespace() { start -= 1; }
                if start < col {
                  editor.last_kill = row[start..col].iter().collect();
                  DeleteChar(col - start).execute(&mut editor.state);
                }
              }
              KeyCode::Char('y' | 'Y') => {
                for ch in editor.last_kill.clone().chars() {
                  InsertChar(ch).execute(&mut editor.state);
                }
              }
              _ => editor.handler.on_key_event(key, &mut editor.state),
            }
          } else if key.code == KeyCode::Delete {
            let col = editor.state.cursor.col;
            RemoveChar(1).execute(&mut editor.state);
            editor.state.cursor.col = col.min(editor.state.lines
              .len_col(editor.state.cursor.row).unwrap_or_default());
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

  operation :editor_row, on: :editor, args: [], returns: :int do |editor, _args|
    "#{editor}.borrow().state.cursor.row as i64"
  end

  operation :render_editor, on: :frame, args: [:editor, :area, :bool, :int], returns: :unit do |frame, args|
    editor, area, focused, linked = args
    <<~RUST.strip
      {
        let mut value = #{editor}.borrow_mut();
        let background = ratatui::style::Color::Rgb(40, 40, 40);
        let foreground = ratatui::style::Color::Rgb(235, 219, 178);
        let theme = edtui::EditorTheme::default()
          .base(ratatui::style::Style::default().fg(foreground).bg(background))
          .selection_style(r2r_learn_tui::linked_style())
          .hide_status_line();
        let theme = if #{focused} {
          theme.cursor_style(ratatui::style::Style::default().fg(background).bg(foreground))
        } else {
          theme.cursor_style(ratatui::style::Style::default())
        };
        let prior = usize::try_from(#{linked}).ok().map(|row| {
          use edtui::actions::{Execute, SelectLine};
          // Borrow the visual selection only for this draw. The editor caret,
          // editing mode and actual selection remain independent of Rust browsing.
          let state = &mut value.state;
          let prior = (state.cursor, state.selection.take());
          let mode = state.mode;
          if !#{focused} { state.cursor = edtui::Index2::new(row, 0); }
          SelectLine.execute(state);
          state.mode = mode;
          prior
        });
        let syntax = edtui::SyntaxHighlighter::new("gruvbox-dark", "rb");
        let view = edtui::EditorView::new(&mut value.state)
          .theme(theme).wrap(true).tab_width(2).syntax_highlighter(Some(syntax));
        #{frame}.render_widget(view, #{area});
        if let Some((cursor, selection)) = prior {
          value.state.cursor = cursor;
          value.state.selection = selection;
        }
      }
    RUST
  end
end
