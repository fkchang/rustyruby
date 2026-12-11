extern crate gpui_kit as gpui;
use gpui_kit::*;
use gpui_kit::component::{ActiveTheme, Disableable, Selectable};
use gpui_kit::component::button::Button;
use gpui_kit::component::checkbox::Checkbox;
use gpui_kit::component::input::{Input, InputEvent, InputState};
use gpui_kit::component::tab::{Tab, TabBar};
use gpui_kit::component::table::{Table, TableBody, TableCell, TableRow};

#[derive(Default)]
struct LatestRows {
    input: Option<String>,
    revision: u64,
    value: Vec<String>,
    loading: bool,
}

impl LatestRows {
    fn begin(&mut self, input: String) -> Option<u64> {
        if self.input.as_ref() == Some(&input) { return None; }
        self.input = Some(input);
        self.revision = self.revision.checked_add(1).expect("resource revision exhausted");
        self.loading = true;
        Some(self.revision)
    }

    fn finish(&mut self, revision: u64, rows: Vec<String>) -> bool {
        if revision != self.revision { return false; }
        // The spike uses each unique string as both row identity and display value.
        let mut seen = std::collections::HashSet::new();
        self.value = rows.into_iter().filter(|row| seen.insert(row.clone())).collect();
        self.loading = false;
        true
    }
}
