# A deliberately small, typed facade for a single Ratatui screen.
# UI is a Ruby source alias; the lowerings call Ratatui 0.29.0 directly.
native_surface 'ratatui::UI', version: '=0.29.0' do
  operation :run, on: :class, args: [], yields: :terminal do |_receiver, _args, terminal, body|
    <<~RUST.strip
      {
        let mut #{terminal} = ratatui::init();
        let r2r_draw_result: std::io::Result<()> = (|| {
          #{body}
          Ok(())
        })();
        let r2r_restore_result = ratatui::try_restore();
        drop(#{terminal});
        let mut r2r_failed = false;
        if let Err(error) = r2r_draw_result {
          eprintln!("terminal draw failed: {error}");
          r2r_failed = true;
        }
        if let Err(error) = r2r_restore_result {
          eprintln!("terminal restore failed: {error}");
          r2r_failed = true;
        }
        if r2r_failed {
          std::process::exit(1);
        }
      }
    RUST
  end

  operation :draw, on: :terminal, args: [], yields: :frame do |terminal, _args, frame, body|
    <<~RUST.strip
      #{terminal}.draw(|#{frame}| {
        #{body}
      }).map(|_| ())?
    RUST
  end

  operation :bordered, on: :class, args: [], returns: :block do |_receiver, _args|
    'ratatui::widgets::Block::bordered()'
  end

  operation :rounded, on: :block, args: [], returns: :block do |block, _args|
    "(#{block}).border_set(ratatui::symbols::border::ROUNDED)"
  end

  operation :title, on: :block, args: [:string], returns: :block do |block, args|
    "(#{block}).title(#{args.fetch(0)})"
  end

  # Keep an overwritten app title evaluated and typed before the box title.
  operation :title_text, on: :class, args: [:string], returns: :string do |_receiver, args|
    args.fetch(0)
  end

  operation :paragraph, on: :class, args: [:string], returns: :paragraph do |_receiver, args|
    "ratatui::widgets::Paragraph::new(#{args.fetch(0)})"
  end

  operation :join_lines, on: :class, args: [:string, :string], returns: :string do |_receiver, args|
    "format!(\"{}\\n{}\", #{args.fetch(0)}, #{args.fetch(1)})"
  end

  operation :centered, on: :paragraph, args: [], returns: :paragraph do |paragraph, _args|
    "(#{paragraph}).alignment(ratatui::layout::Alignment::Center)"
  end

  operation :yellow, on: :paragraph, args: [], returns: :paragraph do |paragraph, _args|
    "(#{paragraph}).style(ratatui::style::Color::Yellow)"
  end

  { red: 'Red', green: 'Green', orange: 'Indexed(214)' }.each do |name, color|
    operation name, on: :paragraph, args: [], returns: :paragraph do |paragraph, _args|
      "(#{paragraph}).style(ratatui::style::Color::#{color})"
    end
  end

  operation :block, on: :paragraph, args: [:block], returns: :paragraph do |paragraph, args|
    "(#{paragraph}).block(#{args.fetch(0)})"
  end

  operation :area, on: :frame, args: [], returns: :area do |frame, _args|
    "#{frame}.area()"
  end

  operation :render, on: :frame, args: [:paragraph, :area], returns: :unit do |frame, args|
    "#{frame}.render_widget(#{args.fetch(0)}, #{args.fetch(1)})"
  end

  operation :pause, on: :class, args: [:int], returns: :unit do |_receiver, args|
    "std::thread::sleep(std::time::Duration::from_secs(u64::try_from(#{args.fetch(0)}).expect(\"pause requires nonnegative seconds\")))"
  end
end
