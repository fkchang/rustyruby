mod ratcn_panel {
    use ratatui::{layout::Rect, widgets::Paragraph};
    use ratcn::{
        runtime::{DeclareCtx, FocusState},
        Button, Input, InputState, List, ListItem,
    };

    #[derive(Default)]
    pub struct State {
        pub focus: FocusState,
        pub search: Option<SearchFrame>,
        query: InputState,
        cursor: Option<String>,
        selected: Option<String>,
    }

    pub struct SearchFrame {
        id: String,
        visible: Vec<String>,
    }

    pub enum Message {
        Focus(FocusState),
        Activate(String),
        Query(InputState),
        Move(String),
        Select(String),
        ClearSearch,
    }

    impl State {
        pub fn dispatch(&mut self, action: Message) -> String {
            match action {
                Message::Focus(focus) => self.focus = focus,
                Message::Activate(id) => return id,
                Message::Query(query) => {
                    if self.query.value() != query.value() {
                        self.cursor = None;
                    }
                    self.query = query;
                }
                Message::Move(id) => self.cursor = Some(id),
                Message::Select(id) => {
                    if let Some(frame) = &self.search {
                        if frame.visible.contains(&id) {
                            let action = format!("{}.{}", frame.id, id);
                            self.cursor = Some(id.clone());
                            self.selected = Some(id);
                            return action;
                        }
                    }
                }
                Message::ClearSearch => {
                    if self.search.is_some() && !self.query.value().is_empty() {
                        self.query = InputState::default();
                        self.cursor = None;
                    }
                }
            }
            String::new()
        }
    }

    pub fn searchable(
        ctx: &mut DeclareCtx<'_, State, Message>,
        rows: &mut impl Iterator<Item = Rect>,
        ids: &mut std::collections::HashSet<String>,
        id: String,
        choices: &str,
    ) -> Result<SearchFrame, String> {
        let input_id = format!("{id}.query");
        let list_id = format!("{id}.results");
        let clear_id = format!("{id}.clear_search");
        for control in [&input_id, &list_id, &clear_id] {
            if !ids.insert(control.clone()) {
                return Err(format!("duplicate control ID: {control:?}"));
            }
        }

        let choices = choices
            .lines()
            .map(|choice| {
                choice
                    .split_once('\t')
                    .ok_or_else(|| String::from("invalid searchable choice"))
            })
            .collect::<Result<Vec<_>, _>>()?;
        let query = ctx.state().query.value();
        let can_clear = !query.is_empty();
        let query = query.trim().to_lowercase();
        let items: Vec<_> = choices
            .iter()
            .filter(|(_, label)| label.to_lowercase().contains(&query))
            .map(|(id, label)| ListItem::new((*id).to_owned(), *label))
            .collect();
        let mut frame = SearchFrame {
            id,
            visible: Vec::new(),
        };

        if let Some(area) = rows.next() {
            ctx.component(
                input_id,
                Input::new()
                    .placeholder("Search choices")
                    .value(|state: &State| &state.query, Message::Query),
                area,
            );
        }
        if let Some(mut area) = rows.next() {
            for _ in 1..choices.len().clamp(1, 6) {
                if let Some(row) = rows.next() {
                    area.height += row.height;
                }
            }
            if items.is_empty() {
                let message = if choices.is_empty() {
                    "No records"
                } else {
                    "No matches"
                };
                ctx.paint_widget(Paragraph::new(message), area);
            } else {
                frame.visible = items.iter().map(|item| item.value().clone()).collect();
                ctx.component(
                    list_id,
                    List::new(items)
                        .item_focus(
                            |state: &State| state.cursor.clone(),
                            |id, _| Message::Move(id),
                        )
                        .selection(|state: &State| state.selected.clone(), Message::Select),
                    area,
                );
            }
        }
        if let Some(area) = rows.next() {
            ctx.component(
                clear_id,
                Button::new("Clear search")
                    .disabled(!can_clear)
                    .on_press(|| Message::ClearSearch),
                area,
            );
        }
        Ok(frame)
    }
}
