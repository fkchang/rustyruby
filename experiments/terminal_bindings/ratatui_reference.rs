use ratatui::style::Stylize;
use ratatui::widgets::{Block, Paragraph};
use std::io;
use std::time::Duration;

fn main() -> io::Result<()> {
    let mut terminal = ratatui::try_init()?;
    let draw = terminal.draw(|frame| {
        let block = Block::bordered().title("Welcome");
        let greeting = Paragraph::new("Hello, Ratatui! 🐭")
            .centered()
            .yellow()
            .block(block);
        frame.render_widget(greeting, frame.area());
    });
    if draw.is_ok() {
        std::thread::sleep(Duration::from_secs(5));
    }
    let restored = ratatui::try_restore();
    draw?;
    restored
}
