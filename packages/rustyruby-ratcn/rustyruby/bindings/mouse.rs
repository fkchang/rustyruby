mod ratcn_mouse {
    use super::ratcn_panel::{Message, State};
    use ratatui::crossterm::{
        event::{
            DisableMouseCapture, EnableMouseCapture, Event, MouseButton, MouseEvent, MouseEventKind,
        },
        execute,
    };
    use ratcn::runtime::{EventResult, Ratcn};
    use std::io;

    pub struct Capture;

    impl Capture {
        pub fn enable() -> io::Result<Self> {
            let capture = Self;
            execute!(io::stdout(), EnableMouseCapture)?;
            Ok(capture)
        }
    }

    impl Drop for Capture {
        fn drop(&mut self) {
            let _ = execute!(io::stdout(), DisableMouseCapture);
        }
    }

    pub fn route(
        engine: &mut Ratcn<State, Message>,
        state: &mut State,
        mouse: MouseEvent,
    ) -> String {
        let eligible = match mouse.kind {
            MouseEventKind::Down(MouseButton::Left) => {
                state.pointer_pressed = true;
                true
            }
            MouseEventKind::Up(MouseButton::Left) => std::mem::take(&mut state.pointer_pressed),
            MouseEventKind::Moved | MouseEventKind::Drag(MouseButton::Left) => true,
            _ => return String::new(),
        };
        // A stale release still ends the retained engine's gesture. Its
        // messages no longer belong to a valid terminal press.
        match engine.handle_event(Event::Mouse(mouse), state) {
            EventResult::Emit(message) if eligible => state.dispatch_mouse(message),
            _ => String::new(),
        }
    }
}
