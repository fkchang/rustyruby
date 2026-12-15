use_plugin '../../../rustyruby-process-stream/rustyruby/bindings/process_stream.rb'
use_plugin '../../../rustyruby-ratatui/rustyruby/bindings/widgets.rb'
use_plugin './learn_workspace.rb'
use_plugin './learn_tui_editor.rb'

# A slot keeps one optional core handle alive across compiled Ruby UI events.
# Only process mechanics live here; records and interaction state remain Ruby.
extend_surface 'os_pipe::ProcessStream' do
  operation :slot, on: :class, args: [], returns: :slot do |_receiver, _args|
    'std::rc::Rc::new(std::cell::RefCell::new(None::<r2r_process_stream::R2rProcess>))'
  end

  operation :launch, on: :slot,
    args: [:string, :string, :string, :string, :string, :string, :string, :string, :string],
    returns: :unit do |slot, args|
    core, action, root, id, compiler, workspace, revision, payload, stop_token = args
    <<~RUST.strip
      {
        let process = r2r_process_stream::Builder::new(#{core})
          .arg(#{action}).arg(#{root}).arg(#{id}).arg(#{compiler})
          .arg(#{workspace}).arg(#{revision}).arg(#{payload}).arg(#{stop_token}).start();
        *#{slot}.borrow_mut() = Some(process);
      }
    RUST
  end

  operation :poll_action, on: :slot, args: [], returns: :event do |slot, _args|
    "#{slot}.borrow_mut().as_mut().expect(\"pending core handle\").poll()"
  end

  operation :finish, on: :slot, args: [], returns: :unit do |slot, _args|
    "{ if let Some(mut process) = #{slot}.borrow_mut().take() { process.close(); } }"
  end

  # Catalog/select/source are finite queries. The argv boundary is identical
  # to actions; no shell or Ruby interpreter runs these requests.
  operation :query, on: :class,
    args: [:string, :string, :string, :string, :string, :string, :string, :string, :string],
    returns: :string do |_receiver, args|
    core, action, root, id, compiler, workspace, revision, payload, stop_token = args
    <<~RUST.strip
      {
        match std::process::Command::new(#{core})
          .arg(#{action}).arg(#{root}).arg(#{id}).arg(#{compiler})
          .arg(#{workspace}).arg(#{revision}).arg(#{payload}).arg(#{stop_token})
          .stdin(std::process::Stdio::null()).output() {
          Ok(output) if output.stdout.len() <= 100_000 => String::from_utf8_lossy(&output.stdout).into_owned(),
          Ok(_) => String::from("error\\tcore response too large\\n"),
          Err(error) => format!("error\\tCannot start learning core: {error}\\n"),
        }
      }
    RUST
  end
end

extend_surface 'ratatui::UI' do
  operation :scroll_lines, on: :paragraph, args: [:int], returns: :paragraph do |paragraph, args|
    "(#{paragraph}).scroll((u16::try_from(#{args[0]}).unwrap_or(u16::MAX), 0))"
  end

  operation :preview, on: :class, args: [], returns: :rust_preview do |_receiver, _args|
    'std::rc::Rc::new(std::cell::RefCell::new(r2r_learn_tui::Preview::default()))'
  end

  operation :preview_replace, on: :rust_preview, args: [:string, :bool, :string, :string],
    returns: :int do |preview, args|
    <<~RUST.strip
      {
        use edtui::syntect::{easy::HighlightLines, highlighting::ThemeSet, parsing::SyntaxSet};
        use ratatui::{style::{Color, Style}, text::{Line, Span}};
        static SYNTAXES: std::sync::LazyLock<SyntaxSet> = std::sync::LazyLock::new(SyntaxSet::load_defaults_newlines);
        static THEMES: std::sync::LazyLock<ThemeSet> = std::sync::LazyLock::new(ThemeSet::load_defaults);
        let text = #{args[0]};
        let code = #{args[1]};
        let mut preview = #{preview}.borrow_mut();
        preview.map = if code {
          r2r_learn_workspace::LineMap::parse(&#{args[2]}, &text, &#{args[3]}).unwrap_or_default()
        } else { Default::default() };
        // Large previews stay scrollable without spending time highlighting long lines.
        let mut highlight = if code && text.len() <= 32_768 && text.lines().all(|line| line.len() <= 2_048) {
          SYNTAXES.find_syntax_by_extension("rs").zip(THEMES.themes.get("base16-ocean.dark"))
            .map(|(syntax, theme)| HighlightLines::new(syntax, theme))
        } else { None };
        preview.lines = text.lines().map(|line| {
          let mut visible = String::new();
          for ch in line.chars() {
            match ch {
              '\\t' => visible.push_str("  "),
              ch if ch.is_control() => visible.push('\\u{fffd}'),
              ch => visible.push(ch),
            }
          }
          if let Some(highlight) = highlight.as_mut() {
            visible.push('\\n');
            if let Ok(spans) = highlight.highlight_line(&visible, &SYNTAXES) {
              return Line::from(spans.into_iter().map(|(style, token)| {
                let color = style.foreground;
                Span::styled(token.trim_end_matches('\\n').to_owned(),
                  Style::default().fg(Color::Rgb(color.r, color.g, color.b)))
              }).collect::<Vec<_>>());
            }
            visible.pop();
          }
          Line::raw(visible)
        }).collect();
        if code {
          text.lines().position(|line| {
            let line = line.trim_start();
            line.starts_with("fn main(") || line == "#[test]"
          }).unwrap_or(0) as i64
        } else { 0 }
      }
    RUST
  end

  operation :preview_length, on: :rust_preview, args: [], returns: :int do |preview, _args|
    "#{preview}.borrow().lines.len() as i64"
  end

  operation :preview_width, on: :rust_preview, args: [], returns: :int do |preview, _args|
    "#{preview}.borrow().lines.iter().map(|line| line.width()).max().unwrap_or(0) as i64"
  end

  operation :preview_ruby_row, on: :rust_preview, args: [:int], returns: :int do |preview, args|
    "#{preview}.borrow().map.ruby_line(#{args[0]} as usize).map_or(-1, |row| row as i64)"
  end

  operation :preview_first_rust_row, on: :rust_preview, args: [:int], returns: :int do |preview, args|
    "#{preview}.borrow().map.rust_ranges(#{args[0]} as usize).first().map_or(-1, |&(row, _)| row as i64)"
  end

  operation :render_preview, on: :frame, args: [:rust_preview, :area, :int, :int, :int, :int],
    returns: :unit do |frame, args|
    preview, area, row, column, current, linked = args
    <<~RUST.strip
      {
        use ratatui::{layout::Rect, style::{Color, Style}};
        let preview = #{preview}.borrow();
        let lines = &preview.lines;
        let area = #{area};
        let row = usize::try_from(#{row}).unwrap_or(0).min(lines.len());
        let end = row.saturating_add(usize::from(area.height)).min(lines.len());
        let column = u16::try_from(#{column}).unwrap_or(u16::MAX);
        let style = Style::default().fg(Color::Rgb(235, 219, 178)).bg(Color::Rgb(40, 40, 40));
        let body = Rect::new(area.x + 2, area.y, area.width.saturating_sub(2), area.height);
        let paragraph = ratatui::widgets::Paragraph::new(lines[row..end].to_vec()).scroll((0, column))
          .style(style);
        #{frame}.buffer_mut().set_style(area, style);
        #{frame}.render_widget(paragraph, body);
        let linked = usize::try_from(#{linked}).ok();
        for index in row..end {
          let linked_row = linked.is_some_and(|line| preview.map.ruby_line(index) == Some(line));
          let y = area.y + (index - row) as u16;
          if linked_row {
            #{frame}.buffer_mut().set_style(Rect::new(area.x, y, area.width, 1), r2r_learn_tui::linked_style());
          }
          let mark = if index as i64 == #{current} { "›" } else if linked_row { "│" } else { " " };
          let marker_style = if linked_row { r2r_learn_tui::linked_style() } else { style };
          #{frame}.buffer_mut().set_string(area.x, y, mark, marker_style);
        }
      }
    RUST
  end
end
