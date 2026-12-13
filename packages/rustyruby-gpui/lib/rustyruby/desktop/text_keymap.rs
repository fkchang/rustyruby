use gpui_kit::component::input::{
    AnyInputState, Backspace, Delete, DeleteToNextWordEnd, MoveDown, MoveEnd, MoveHome, MoveLeft,
    MoveRight, MoveToNextWord, MoveToPreviousWord, MoveUp, Rope, RopeExt,
};
use gpui_kit::{App, InputPreference, Keystroke, Subscription, Window};
use std::{cell::RefCell, ops::Range};

/// One instance per field. The subscription returned by `install` owns this
/// buffer, so an editor's kill never becomes another field's yank.
pub struct TextKeymap {
    emacs: bool,
    last_kill: RefCell<String>,
}

struct Snapshot {
    text: Rope,
    cursor: usize,
    selection: Range<usize>,
    editable: bool,
    multi_line: bool,
}

impl TextKeymap {
    pub fn new(emacs: bool) -> Self {
        Self {
            emacs,
            last_kill: RefCell::new(String::new()),
        }
    }

    /// Install once for a field, retaining the returned subscription for the
    /// field's lifetime. GPUI resolves input actions before div key capture,
    /// so an interceptor is required to replace its Ctrl-K/Ctrl-Y bindings.
    pub fn install(self, target: AnyInputState, cx: &mut App) -> Subscription {
        cx.intercept_keystrokes(move |event, window, cx| {
            if event.input_preference == InputPreference::CharacterInput {
                return;
            }
            if self.handle(&target, &event.keystroke, window, cx) {
                cx.stop_propagation();
            }
        })
    }

    fn handle(
        &self,
        target: &AnyInputState,
        stroke: &Keystroke,
        window: &mut Window,
        cx: &mut App,
    ) -> bool {
        let focus = target.focus_handle(cx);
        if !focus.is_focused(window) {
            return false;
        }
        let mac = cx.platform_info().is_mac();
        if !mac && !self.emacs {
            return false;
        }
        let modifiers = stroke.modifiers;
        if modifiers.platform || modifiers.function || modifiers.shift {
            return false;
        }
        let key = stroke.key.to_ascii_lowercase();
        let command = if modifiers.control && !modifiers.alt {
            match key.as_str() {
                "d" => "delete",
                "n" => "down",
                "p" => "up",
                "k" => "kill-end",
                "y" => "yank",
                "t" => "transpose",
                "o" => "open-line",
                "u" if self.emacs => "kill-start",
                "w" if self.emacs => "kill-word",
                "a" if !mac && self.emacs => "home",
                "e" if !mac && self.emacs => "end",
                "b" if !mac && self.emacs => "left",
                "f" if !mac && self.emacs => "right",
                "h" if !mac && self.emacs => "backspace",
                _ => return false,
            }
        } else if modifiers.alt && !modifiers.control {
            match key.as_str() {
                "f" => "next-word",
                "b" => "previous-word",
                "d" => "delete-next-word",
                _ => return false,
            }
        } else {
            return false;
        };

        let Some(snapshot) = snapshot(target, cx) else {
            return false;
        };
        let mutating = matches!(
            command,
            "delete"
                | "backspace"
                | "delete-next-word"
                | "kill-end"
                | "kill-start"
                | "kill-word"
                | "yank"
                | "transpose"
                | "open-line"
        );
        if mutating && !snapshot.editable {
            return false;
        }
        if command == "open-line" && !snapshot.multi_line {
            return false;
        }

        match command {
            "down" => focus.dispatch_action(&MoveDown, window, cx),
            "up" => focus.dispatch_action(&MoveUp, window, cx),
            "home" => focus.dispatch_action(&MoveHome, window, cx),
            "end" => focus.dispatch_action(&MoveEnd, window, cx),
            "left" => focus.dispatch_action(&MoveLeft, window, cx),
            "right" => focus.dispatch_action(&MoveRight, window, cx),
            "next-word" => focus.dispatch_action(&MoveToNextWord, window, cx),
            "previous-word" => focus.dispatch_action(&MoveToPreviousWord, window, cx),
            "delete" => focus.dispatch_action(&Delete, window, cx),
            "backspace" => focus.dispatch_action(&Backspace, window, cx),
            "delete-next-word" => focus.dispatch_action(&DeleteToNextWordEnd, window, cx),
            "kill-end" | "kill-start" | "kill-word" => {
                let range = kill_range(&snapshot, command);
                if range.start < range.end {
                    let killed = snapshot.text.slice(range.clone()).to_string();
                    replace_range(target, range, "", window, cx);
                    *self.last_kill.borrow_mut() = killed;
                }
            }
            "yank" => {
                let killed = self.last_kill.borrow().clone();
                if !killed.is_empty() {
                    replace_range(target, snapshot.selection, &killed, window, cx);
                }
            }
            "transpose" => {
                if snapshot.selection.is_empty() {
                    if let Some((range, replacement)) = transpose(&snapshot) {
                        replace_range(target, range, &replacement, window, cx);
                    }
                }
            }
            "open-line" => {
                let cursor = snapshot.selection.start;
                replace_range(target, snapshot.selection, "\n", window, cx);
                set_caret(target, cursor, cx);
            }
            _ => unreachable!(),
        }
        true
    }
}

fn snapshot(target: &AnyInputState, cx: &App) -> Option<Snapshot> {
    macro_rules! read {
        ($entity:expr) => {{
            let state = $entity.read(cx);
            if state.presentation().is_masked() {
                return None;
            }
            Some(Snapshot {
                text: state.text().clone(),
                cursor: state.cursor(),
                selection: state.selected_range(),
                editable: state.is_editable(),
                multi_line: state.is_multi_line(),
            })
        }};
    }
    match target {
        AnyInputState::Input(entity) => read!(entity),
        AnyInputState::Textarea(entity) => read!(entity),
        AnyInputState::Editor(entity) => read!(entity),
        _ => None,
    }
}

fn replace_range(
    target: &AnyInputState,
    range: Range<usize>,
    text: &str,
    window: &mut Window,
    cx: &mut App,
) {
    macro_rules! replace {
        ($entity:expr) => {{
            $entity.update(cx, |state, cx| {
                state.set_selected_range(range.clone(), cx);
                state.replace(text.to_owned(), window, cx);
            });
        }};
    }
    match target {
        AnyInputState::Input(entity) => replace!(entity),
        AnyInputState::Textarea(entity) => replace!(entity),
        AnyInputState::Editor(entity) => replace!(entity),
        _ => {}
    }
}

fn set_caret(target: &AnyInputState, offset: usize, cx: &mut App) {
    macro_rules! set {
        ($entity:expr) => {{
            $entity.update(cx, |state, cx| state.set_selected_range(offset..offset, cx));
        }};
    }
    match target {
        AnyInputState::Input(entity) => set!(entity),
        AnyInputState::Textarea(entity) => set!(entity),
        AnyInputState::Editor(entity) => set!(entity),
        _ => {}
    }
}

fn kill_range(snapshot: &Snapshot, command: &str) -> Range<usize> {
    if !snapshot.selection.is_empty() {
        return snapshot.selection.clone();
    }
    let cursor = snapshot.cursor.min(snapshot.text.len());
    let row = snapshot.text.offset_to_position(cursor).line as usize;
    let start = snapshot.text.line_start_offset(row);
    let end = snapshot.text.line_end_offset(row);
    match command {
        "kill-end" => {
            let end = if cursor == end && end < snapshot.text.len() {
                end + 1
            } else {
                end
            };
            cursor..end
        }
        "kill-start" => start..cursor,
        "kill-word" => {
            let prefix = snapshot.text.slice(start..cursor).to_string();
            let mut begin = prefix.len();
            for ch in prefix.chars().rev().take_while(|ch| ch.is_whitespace()) {
                begin -= ch.len_utf8();
            }
            for ch in prefix[..begin]
                .chars()
                .rev()
                .take_while(|ch| !ch.is_whitespace())
            {
                begin -= ch.len_utf8();
            }
            (start + begin)..cursor
        }
        _ => cursor..cursor,
    }
}

fn transpose(snapshot: &Snapshot) -> Option<(Range<usize>, String)> {
    let cursor = snapshot.cursor.min(snapshot.text.len());
    let row = snapshot.text.offset_to_position(cursor).line as usize;
    let start = snapshot.text.line_start_offset(row);
    let line = snapshot.text.slice_line(row).to_string();
    let chars: Vec<_> = line.char_indices().collect();
    if chars.len() < 2 {
        return None;
    }
    let column = cursor.saturating_sub(start);
    let index = chars.iter().take_while(|(byte, _)| *byte < column).count();
    if index == 0 {
        return None;
    }
    let (left, right) = if index == chars.len() {
        (index - 2, index - 1)
    } else {
        (index - 1, index)
    };
    let end = chars.get(right + 1).map_or(line.len(), |(byte, _)| *byte);
    Some((
        (start + chars[left].0)..(start + end),
        format!("{}{}", chars[right].1, chars[left].1),
    ))
}

pub fn edit_menu() -> gpui_kit::Menu {
    use gpui_kit::component::input::{Copy, Cut, Paste, Redo, SelectAll, Undo};
    use gpui_kit::{Menu, MenuItem, OsAction};
    Menu::new("Edit").items([
        MenuItem::os_action("Undo", Undo, OsAction::Undo),
        MenuItem::os_action("Redo", Redo, OsAction::Redo),
        MenuItem::separator(),
        MenuItem::os_action("Cut", Cut, OsAction::Cut),
        MenuItem::os_action("Copy", Copy, OsAction::Copy),
        MenuItem::os_action("Paste", Paste, OsAction::Paste),
        MenuItem::separator(),
        MenuItem::os_action("Select All", SelectAll, OsAction::SelectAll),
    ])
}
