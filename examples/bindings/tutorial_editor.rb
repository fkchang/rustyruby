# Additional typed Ratatui operations for the JSON editor tutorial.
# State transitions and event handling remain in the Ruby programs.
use_plugin './tutorial_ui.rb'

extend_surface 'ratatui::UI' do
  dependency 'serde_json', version: '=1.0.151'
  operation :pairs, on: :class, args: [], returns: :pairs do |_receiver, _args|
    'std::collections::BTreeMap::<String, String>::new()'
  end

  operation :save, on: :pairs, args: [:string, :string], returns: :unit do |pairs, args|
    "{ #{pairs}.insert(#{args[0]}, #{args[1]}); }"
  end

  operation :rows, on: :class, args: [:pairs], returns: :list do |_receiver, args|
    <<~RUST.strip
      ratatui::widgets::List::new(#{args[0]}.iter().map(|(key, value)| {
        ratatui::widgets::ListItem::new(format!("{:<25} : {}", key, value))
          .style(ratatui::style::Color::Yellow)
      }).collect::<Vec<_>>())
    RUST
  end

  operation :render_list, on: :frame, args: [:list, :area], returns: :unit do |frame, args|
    "#{frame}.render_widget(#{args[0]}, #{args[1]})"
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

  # Rects are calculated from frame.area on every draw, including after resize.
  operation :top, on: :area, args: [], returns: :area do |area, _args|
    "ratatui::layout::Rect::new(#{area}.x, #{area}.y, #{area}.width, #{area}.height.min(3))"
  end
  operation :body, on: :area, args: [], returns: :area do |area, _args|
    <<~RUST.strip
      { let r = #{area}; let top = r.height.min(3); let bottom = r.height.saturating_sub(top).min(3);
        ratatui::layout::Rect::new(r.x, r.y + top, r.width, r.height - top - bottom) }
    RUST
  end
  operation :footer, on: :area, args: [], returns: :area do |area, _args|
    <<~RUST.strip
      { let r = #{area}; let h = r.height.min(3);
        ratatui::layout::Rect::new(r.x, r.y + r.height - h, r.width, h) }
    RUST
  end
  operation :left, on: :area, args: [], returns: :area do |area, _args|
    "ratatui::layout::Rect::new(#{area}.x, #{area}.y, #{area}.width / 2, #{area}.height)"
  end
  operation :right, on: :area, args: [], returns: :area do |area, _args|
    "ratatui::layout::Rect::new(#{area}.x + #{area}.width / 2, #{area}.y, #{area}.width - #{area}.width / 2, #{area}.height)"
  end
  operation :inset, on: :area, args: [], returns: :area do |area, _args|
    <<~RUST.strip
      { let r = #{area}; let x = r.width.min(2) / 2; let y = r.height.min(2) / 2;
        ratatui::layout::Rect::new(r.x + x, r.y + y, r.width.saturating_sub(2*x), r.height.saturating_sub(2*y)) }
    RUST
  end
  operation :popup, on: :area, args: [], returns: :area do |area, _args|
    <<~RUST.strip
      { let r = #{area}; let w = ((u32::from(r.width) * 60) / 100).max(12).min(u32::from(r.width)) as u16;
        let h = ((u32::from(r.height) * 25) / 100).max(4).min(u32::from(r.height)) as u16;
        ratatui::layout::Rect::new(r.x + (r.width - w)/2, r.y + (r.height - h)/2, w, h) }
    RUST
  end

  operation :active, on: :block, args: [], returns: :block do |block, _args|
    "(#{block}).style(ratatui::style::Style::default().bg(ratatui::style::Color::LightYellow).fg(ratatui::style::Color::Black))"
  end
  operation :dark, on: :paragraph, args: [], returns: :paragraph do |paragraph, _args|
    "(#{paragraph}).style(ratatui::style::Style::default().bg(ratatui::style::Color::DarkGray))"
  end

  # Ruby owns whether to output; serde_json handles the actual serialization.
  operation :json, on: :class, args: [:pairs], returns: :string do |_receiver, args|
    "serde_json::to_string(&#{args[0]}).expect(\"serializing string pairs cannot fail\")"
  end
end
