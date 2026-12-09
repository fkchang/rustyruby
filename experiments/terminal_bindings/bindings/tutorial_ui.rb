# Shared typed Ratatui operations for interactive tutorial applications.
# Applications own their state and event loop; this adapter only translates
# terminal events and a few widget calls to Ratatui 0.29.
use_plugin './ratatui.rb'

# Both blocking and timed input use the same key names. A timeout is a tick,
# whereas a terminal resize is an event that asks the application to redraw.
key_source = lambda do |timeout|
  poll = if timeout
    <<~RUST.strip
      if !event::poll(std::time::Duration::from_millis(
          u64::try_from(#{timeout}).expect("poll timeout requires nonnegative milliseconds")))? {
        break String::from("tick");
      }
    RUST
  end
  <<~RUST.strip
    loop {
      use ratatui::crossterm::event::{self, Event, KeyCode, KeyEventKind, KeyModifiers};
      #{poll}
      match event::read()? {
        Event::Resize(_, _) => break String::from("resize"),
        Event::Key(key) if key.kind == KeyEventKind::Press => {
          if key.modifiers.contains(KeyModifiers::CONTROL) {
            if matches!(key.code, KeyCode::Char('c') | KeyCode::Char('C')) {
              break String::from("ctrl-c");
            }
            if let KeyCode::Char(ch) = key.code {
              break format!("ctrl-{ch}");
            }
          }
          let name = match key.code {
            KeyCode::Char(ch) if key.modifiers.contains(KeyModifiers::ALT) => format!("alt-{ch}"),
            KeyCode::Char(ch) if key.modifiers.contains(KeyModifiers::SUPER) => format!("super-{ch}"),
            KeyCode::Char(ch) => ch.to_string(),
            KeyCode::Right => String::from("right"),
            KeyCode::Left => String::from("left"),
            KeyCode::Up => String::from("up"),
            KeyCode::Down => String::from("down"),
            KeyCode::Tab | KeyCode::BackTab => String::from("tab"),
            KeyCode::Enter => String::from("enter"),
            KeyCode::Esc => String::from("esc"),
            KeyCode::Backspace => String::from("backspace"),
            KeyCode::F(number) => format!("f{number}"),
            KeyCode::Home => String::from("home"),
            KeyCode::End => String::from("end"),
            KeyCode::PageUp => String::from("pageup"),
            KeyCode::PageDown => String::from("pagedown"),
            KeyCode::Delete => String::from("delete"),
            KeyCode::Insert => String::from("insert"),
            other => format!("key-{other:?}").to_lowercase(),
          };
          break name;
        }
        _ => continue,
      }
    }
  RUST
end

extend_surface 'ratatui::UI' do
  # Keep stdout clean for programs which emit machine-readable data after the
  # terminal session. Crossterm still reads keys from the process's terminal.
  operation :run_stderr, on: :class, args: [], yields: :terminal do |_receiver, _args, terminal, body|
    <<~RUST.strip
      {
        use ratatui::crossterm::{execute, cursor::Show, terminal::{enable_raw_mode, disable_raw_mode, EnterAlternateScreen, LeaveAlternateScreen}};
        let r2r_setup_result: std::io::Result<()> = (|| {
          enable_raw_mode()?;
          execute!(std::io::stderr(), EnterAlternateScreen)?;
          Ok(())
        })();
        if let Err(error) = r2r_setup_result {
          let _ = disable_raw_mode();
          let _ = execute!(std::io::stderr(), LeaveAlternateScreen);
          let _ = execute!(std::io::stderr(), Show);
          eprintln!("terminal setup failed: {error}");
          std::process::exit(1);
        }
        let r2r_backend = ratatui::backend::CrosstermBackend::new(std::io::stderr());
        let mut #{terminal} = match ratatui::Terminal::new(r2r_backend) {
          Ok(value) => value,
          Err(error) => {
            let _ = disable_raw_mode();
            let _ = execute!(std::io::stderr(), LeaveAlternateScreen);
            let _ = execute!(std::io::stderr(), Show);
            eprintln!("terminal setup failed: {error}");
            std::process::exit(1);
          }
        };
        let r2r_draw_result = std::panic::catch_unwind(std::panic::AssertUnwindSafe(
          || -> std::io::Result<()> {
            #{body}
            Ok(())
          }
        ));
        // Attempt every restoration step, even if an earlier one failed.
        let r2r_raw_result = disable_raw_mode();
        let r2r_screen_result = execute!(std::io::stderr(), LeaveAlternateScreen);
        let r2r_cursor_result = execute!(std::io::stderr(), Show);
        drop(#{terminal});
        let mut r2r_failed = false;
        if let Err(error) = r2r_raw_result {
          eprintln!("terminal restore failed: {error}");
          r2r_failed = true;
        }
        if let Err(error) = r2r_screen_result {
          eprintln!("terminal restore failed: {error}");
          r2r_failed = true;
        }
        if let Err(error) = r2r_cursor_result {
          eprintln!("terminal restore failed: {error}");
          r2r_failed = true;
        }
        match r2r_draw_result {
          Ok(Ok(())) => {},
          Ok(Err(error)) => {
            eprintln!("terminal draw failed: {error}");
            r2r_failed = true;
          }
          Err(payload) => {
            eprintln!("terminal panicked");
            std::panic::resume_unwind(payload);
          }
        }
        if r2r_failed {
          std::process::exit(1);
        }
      }
    RUST
  end

  operation :read_key, on: :terminal, args: [], returns: :string do |_terminal, _args|
    key_source.call(nil)
  end

  operation :poll_key, on: :terminal, args: [:int], returns: :string do |_terminal, args|
    key_source.call(args.fetch(0))
  end


  # `run` wraps its body in an io::Result closure and restores the terminal
  # after the closure returns an error. This exits that closure with an error.
  operation :fail, on: :class, args: [:string], returns: :unit do |_receiver, args|
    "return Err(std::io::Error::other(#{args.fetch(0)}))"
  end

  operation :title_bottom, on: :block, args: [:string], returns: :block do |block, args|
    "(#{block}).title_bottom(#{args.fetch(0)})"
  end

  operation :thick, on: :block, args: [], returns: :block do |block, _args|
    "(#{block}).border_type(ratatui::widgets::BorderType::Thick)"
  end

  operation :title_centered, on: :block, args: [], returns: :block do |block, _args|
    "(#{block}).title_alignment(ratatui::layout::Alignment::Center)"
  end

  operation :span, on: :class, args: [:string], returns: :span do |_receiver, args|
    "ratatui::text::Span::raw(#{args.fetch(0)})"
  end

  operation :line, on: :class, args: [:span], returns: :line do |_receiver, args|
    "ratatui::text::Line::from(vec![#{args.fetch(0)}])"
  end

  operation :add, on: :line, args: [:span], returns: :line do |line, args|
    "{ let mut r2r_line = #{line}; r2r_line.push_span(#{args.fetch(0)}); r2r_line }"
  end

  operation :bold, on: :span, args: [], returns: :span do |span, _args|
    "(#{span}).patch_style(ratatui::style::Style::default().add_modifier(ratatui::style::Modifier::BOLD))"
  end

  operation :bold, on: :line, args: [], returns: :line do |line, _args|
    "(#{line}).patch_style(ratatui::style::Style::default().add_modifier(ratatui::style::Modifier::BOLD))"
  end

  { blue: 'Blue', yellow: 'Yellow' }.each do |name, color|
    operation name, on: :span, args: [], returns: :span do |span, _args|
      "(#{span}).patch_style(ratatui::style::Color::#{color})"
    end
  end

  operation :centered, on: :line, args: [], returns: :line do |line, _args|
    "(#{line}).centered()"
  end

  operation :title_line, on: :block, args: [:line], returns: :block do |block, args|
    "(#{block}).title(#{args.fetch(0)})"
  end

  operation :title_bottom_line, on: :block, args: [:line], returns: :block do |block, args|
    "(#{block}).title_bottom(#{args.fetch(0)})"
  end

  operation :paragraph_line, on: :class, args: [:line], returns: :paragraph do |_receiver, args|
    "ratatui::widgets::Paragraph::new(#{args.fetch(0)})"
  end

  operation :wrapped, on: :paragraph, args: [], returns: :paragraph do |paragraph, _args|
    "(#{paragraph}).wrap(ratatui::widgets::Wrap { trim: false })"
  end

  operation :centered_rect, on: :class, args: [:int, :int, :area], returns: :area do |_receiver, args|
    width, height, area = args
    <<~RUST.strip
      {
        let r2r_width = u16::try_from(#{width}).expect("rect width must fit u16");
        let r2r_height = u16::try_from(#{height}).expect("rect height must fit u16");
        let r2r_area = #{area};
        let r2r_width = r2r_width.min(r2r_area.width);
        let r2r_height = r2r_height.min(r2r_area.height);
        ratatui::layout::Rect::new(
          r2r_area.x + (r2r_area.width - r2r_width) / 2,
          r2r_area.y + (r2r_area.height - r2r_height) / 2,
          r2r_width,
          r2r_height,
        )
      }
    RUST
  end

  operation :append_key, on: :class, args: [:string, :string], returns: :string do |_receiver, args|
    "{ let mut value = #{args[0]}; value.push_str(&#{args[1]}); value }"
  end
  operation :backspace_key, on: :class, args: [:string], returns: :string do |_receiver, args|
    "{ let mut value = #{args[0]}; value.pop(); value }"
  end
end
