mod ratcn_panel {
    use ratatui::{layout::Rect, widgets::Paragraph};
    use ratcn::{
        runtime::{DeclareCtx, FocusState},
        Button, Input, InputState, List, ListItem,
    };
    use std::collections::{HashMap, HashSet};

    #[derive(Default)]
    pub struct State {
        pub focus: FocusState,
        pickers: HashMap<String, Picker>,
        frames: HashMap<String, SearchFrame>,
        empty_query: InputState,
    }

    #[derive(Default)]
    struct Picker {
        query: InputState,
        cursor: Option<String>,
        selected: Option<String>,
    }

    #[derive(Default)]
    pub struct SearchFrame {
        selectable: HashSet<String>,
        visible: HashSet<String>,
        has_list: bool,
        has_clear: bool,
    }

    pub enum Message {
        Focus(FocusState),
        Activate(String),
        Query(String, InputState),
        Move(String, String),
        Select(String, String),
        ClearSearch(String),
    }

    impl State {
        fn query(&self, id: &str) -> &InputState {
            self.pickers
                .get(id)
                .map_or(&self.empty_query, |picker| &picker.query)
        }

        pub fn finish_draw(&mut self, frames: HashMap<String, SearchFrame>) {
            for (id, frame) in &frames {
                if let Some(picker) = self.pickers.get_mut(id) {
                    picker
                        .cursor
                        .take_if(|choice| !frame.visible.contains(choice));
                    picker
                        .selected
                        .take_if(|choice| !frame.selectable.contains(choice));
                }
            }
            if let Some((id, control)) = self.focused_picker() {
                if let Some(frame) = frames.get(id) {
                    if (control == "$results" && !frame.has_list)
                        || (control == "$clear_search" && !frame.has_clear)
                    {
                        self.focus = FocusState::intent([format!("{id}.$query")]);
                    }
                }
            }
            self.frames = frames;
        }

        fn focused_picker(&self) -> Option<(&str, &str)> {
            let (id, control) = self.focus.path().first()?.as_ref().split_once('.')?;
            matches!(control, "$query" | "$results" | "$clear_search").then_some((id, control))
        }

        pub fn clear_focused_search(&mut self) -> String {
            let Some((id, _)) = self.focused_picker() else {
                return String::new();
            };
            self.dispatch(Message::ClearSearch(id.to_owned()))
        }

        pub fn dispatch(&mut self, action: Message) -> String {
            match action {
                Message::Focus(focus) => self.focus = focus,
                Message::Activate(id) => return id,
                Message::Query(id, query) if self.frames.contains_key(&id) => {
                    self.focus = FocusState::intent([format!("{id}.$query")]);
                    let picker = self.pickers.entry(id).or_default();
                    if picker.query.value() != query.value() {
                        picker.cursor = None;
                    }
                    picker.query = query;
                }
                Message::Move(id, choice)
                    if self
                        .frames
                        .get(&id)
                        .is_some_and(|frame| frame.visible.contains(&choice)) =>
                {
                    self.pickers.entry(id).or_default().cursor = Some(choice);
                }
                Message::Select(id, choice)
                    if self
                        .frames
                        .get(&id)
                        .is_some_and(|frame| frame.visible.contains(&choice)) =>
                {
                    let action = format!("{id}.{choice}");
                    let picker = self.pickers.entry(id).or_default();
                    picker.cursor = Some(choice.clone());
                    picker.selected = Some(choice);
                    return action;
                }
                Message::ClearSearch(id)
                    if self.frames.contains_key(&id) && !self.query(&id).value().is_empty() =>
                {
                    self.focus = FocusState::intent([format!("{id}.$query")]);
                    let picker = self.pickers.entry(id).or_default();
                    picker.query = InputState::default();
                    picker.cursor = None;
                }
                _ => {}
            }
            String::new()
        }
    }

    pub fn literal_choices(choices: &str) -> Result<Vec<(String, String)>, String> {
        choices
            .lines()
            .map(|choice| {
                choice
                    .split_once('\t')
                    .map(|(id, label)| (id.to_owned(), label.to_owned()))
                    .ok_or_else(|| String::from("invalid searchable choice"))
            })
            .collect()
    }

    pub fn searchable(
        ctx: &mut DeclareCtx<'_, State, Message>,
        rows: &mut impl Iterator<Item = Rect>,
        ids: &mut HashSet<String>,
        frames: &mut HashMap<String, SearchFrame>,
        id: String,
        choices: Vec<(String, String)>,
        disabled: &str,
    ) -> Result<(), String> {
        if !valid_id(&id) {
            return Err(format!("invalid searchable picker ID: {id:?}"));
        }
        let input_id = format!("{id}.$query");
        let list_id = format!("{id}.$results");
        let clear_id = format!("{id}.$clear_search");
        for control in [&input_id, &list_id, &clear_id] {
            if !ids.insert(control.clone()) {
                return Err(format!("duplicate control ID: {control:?}"));
            }
        }

        let mut frame = SearchFrame::default();
        let query = ctx.state().query(&id).value();
        let can_clear = !query.is_empty();
        let query = query.trim().to_lowercase();
        let mut items = Vec::new();
        let no_records = choices.is_empty();
        let row_limit = choices.len().clamp(1, 6);
        let disabled: HashSet<_> = disabled.split_whitespace().collect();
        for (key, label) in choices {
            if !valid_id(&key) || label.trim().is_empty() || label.chars().any(char::is_control) {
                return Err(format!("invalid searchable choice in {id:?}: {key:?} needs a lowercase ID and single-line label"));
            }
            let action = format!("{id}.{key}");
            if !ids.insert(action.clone()) {
                return Err(format!("duplicate control ID: {action:?}"));
            }
            let enabled = !disabled.contains(key.as_str());
            if enabled {
                frame.selectable.insert(key.clone());
            }
            if label.to_lowercase().contains(&query) {
                if enabled {
                    frame.visible.insert(key.clone());
                }
                items.push(ListItem::new(key, label).disabled(!enabled));
            }
        }

        if let Some(area) = rows.next() {
            let read_id = id.clone();
            let action_id = id.clone();
            ctx.component(
                input_id,
                Input::new().placeholder("Search choices").value(
                    move |state: &State| state.query(&read_id),
                    move |query| Message::Query(action_id.clone(), query),
                ),
                area,
            );
        }
        if let Some(mut area) = rows.next() {
            for _ in 1..row_limit {
                if let Some(row) = rows.next() {
                    area.height += row.height;
                }
            }
            if items.is_empty() {
                let message = if no_records {
                    "No records"
                } else {
                    "No matches"
                };
                ctx.paint_widget(Paragraph::new(message), area);
            } else {
                frame.has_list = !frame.visible.is_empty() && area.width > 0;
                let cursor_id = id.clone();
                let select_id = id.clone();
                let move_id = id.clone();
                let action_id = id.clone();
                ctx.component(
                    list_id,
                    List::new(items)
                        .disabled(!frame.has_list)
                        .item_focus(
                            move |state: &State| {
                                state
                                    .pickers
                                    .get(&cursor_id)
                                    .and_then(|picker| picker.cursor.clone())
                            },
                            move |choice, _| Message::Move(move_id.clone(), choice),
                        )
                        .selection(
                            move |state: &State| {
                                state
                                    .pickers
                                    .get(&select_id)
                                    .and_then(|picker| picker.selected.clone())
                            },
                            move |choice| Message::Select(action_id.clone(), choice),
                        ),
                    area,
                );
            }
        }
        if !frame.has_list {
            frame.visible.clear();
        }
        if let Some(area) = rows.next() {
            frame.has_clear = can_clear && area.width > 0;
            let action_id = id.clone();
            ctx.component(
                clear_id,
                Button::new("Clear search")
                    .disabled(!frame.has_clear)
                    .on_press(move || Message::ClearSearch(action_id.clone())),
                area,
            );
        }
        frames.insert(id, frame);
        Ok(())
    }

    fn valid_id(id: &str) -> bool {
        let mut bytes = id.bytes();
        bytes.next().is_some_and(|first| first.is_ascii_lowercase())
            && bytes.all(|byte| byte.is_ascii_lowercase() || byte.is_ascii_digit() || byte == b'_')
    }
}
