# Additional typed Ratatui list, field, and rectangle operations.
use_plugin './interactive.rb'

extend_surface 'ratatui::UI' do
  operation :list, on: :class, args: [], returns: :list do |_receiver, _args|
    "Vec::<ratatui::widgets::ListItem<'static>>::new()"
  end

  operation :add, on: :list, args: [:string], returns: :list do |list, args|
    "{ let mut items = #{list}; items.push(ratatui::widgets::ListItem::new(#{args[0]})); items }"
  end

  operation :yellow, on: :list, args: [], returns: :list do |list, _args|
    "#{list}.into_iter().map(|item| item.style(ratatui::style::Color::Yellow)).collect::<Vec<_>>()"
  end

  operation :render_list, on: :frame, args: [:list, :area], returns: :unit do |frame, args|
    "#{frame}.render_widget(ratatui::widgets::List::new(#{args[0]}), #{args[1]})"
  end

  operation :render_field, on: :frame, args: [:string, :string, :area, :bool], returns: :unit do |frame, args|
    <<~RUST.strip
      {
        let block = ratatui::widgets::Block::bordered().title(#{args[0]});
        let block = if #{args[3]} {
          block.style(ratatui::style::Style::default()
            .bg(ratatui::style::Color::LightYellow).fg(ratatui::style::Color::Black))
        } else { block };
        #{frame}.render_widget(ratatui::widgets::Paragraph::new(#{args[1]}).block(block), #{args[2]});
      }
    RUST
  end

  operation :clear, on: :frame, args: [:area], returns: :unit do |frame, args|
    "#{frame}.render_widget(ratatui::widgets::Clear, #{args[0]})"
  end

  operation :top, on: :area, args: [:int], returns: :area do |area, args|
    "{ let r = #{area}; let h = u16::try_from(#{args[0]}).expect(\"height must fit u16\").min(r.height); ratatui::layout::Rect::new(r.x, r.y, r.width, h) }"
  end
  operation :body, on: :area, args: [:int, :int], returns: :area do |area, args|
    <<~RUST.strip
      { let r = #{area}; let top = u16::try_from(#{args[0]}).expect("top height must fit u16").min(r.height);
        let bottom = u16::try_from(#{args[1]}).expect("bottom height must fit u16").min(r.height - top);
        ratatui::layout::Rect::new(r.x, r.y + top, r.width, r.height - top - bottom) }
    RUST
  end
  operation :bottom, on: :area, args: [:int], returns: :area do |area, args|
    <<~RUST.strip
      { let r = #{area}; let h = u16::try_from(#{args[0]}).expect("height must fit u16").min(r.height);
        ratatui::layout::Rect::new(r.x, r.y + r.height - h, r.width, h) }
    RUST
  end
  operation :left, on: :area, args: [:int], returns: :area do |area, args|
    "{ let r = #{area}; let pct = u32::try_from(#{args[0]}).expect(\"percent must be nonnegative\").min(100); let w = (u32::from(r.width) * pct / 100) as u16; ratatui::layout::Rect::new(r.x, r.y, w, r.height) }"
  end
  operation :right, on: :area, args: [:int], returns: :area do |area, args|
    "{ let r = #{area}; let pct = u32::try_from(#{args[0]}).expect(\"percent must be nonnegative\").min(100); let left = (u32::from(r.width) * pct / 100) as u16; ratatui::layout::Rect::new(r.x + left, r.y, r.width - left, r.height) }"
  end
  operation :inset, on: :area, args: [:int, :int], returns: :area do |area, args|
    <<~RUST.strip
      { let r = #{area}; let x = u16::try_from(#{args[0]}).expect("inset must fit u16").min(r.width / 2);
        let y = u16::try_from(#{args[1]}).expect("inset must fit u16").min(r.height / 2);
        ratatui::layout::Rect::new(r.x + x, r.y + y, r.width.saturating_sub(2*x), r.height.saturating_sub(2*y)) }
    RUST
  end
  operation :popup, on: :area, args: [:int, :int, :int, :int], returns: :area do |area, args|
    <<~RUST.strip
      { let r = #{area};
        let wp = u32::try_from(#{args[0]}).expect("width percent must be nonnegative").min(100);
        let hp = u32::try_from(#{args[1]}).expect("height percent must be nonnegative").min(100);
        let minw = u32::try_from(#{args[2]}).expect("minimum width must be nonnegative");
        let minh = u32::try_from(#{args[3]}).expect("minimum height must be nonnegative");
        let w = ((u32::from(r.width) * wp) / 100).max(minw).min(u32::from(r.width)) as u16;
        let h = ((u32::from(r.height) * hp) / 100).max(minh).min(u32::from(r.height)) as u16;
        ratatui::layout::Rect::new(r.x + (r.width - w)/2, r.y + (r.height - h)/2, w, h) }
    RUST
  end

  operation :active, on: :block, args: [], returns: :block do |block, _args|
    "(#{block}).style(ratatui::style::Style::default().bg(ratatui::style::Color::LightYellow).fg(ratatui::style::Color::Black))"
  end
  operation :dark, on: :paragraph, args: [], returns: :paragraph do |paragraph, _args|
    "(#{paragraph}).style(ratatui::style::Style::default().bg(ratatui::style::Color::DarkGray))"
  end

end
