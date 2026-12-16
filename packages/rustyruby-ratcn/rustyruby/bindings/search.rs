mod ratcn_panel {
    use super::ratcn_confirmation::Confirmation;
    use super::ratcn_field::Editor;
    use super::ratcn_table::View as TableView;
    use ratatui::{layout::Rect, widgets::Paragraph};
    use ratcn::{
        runtime::{DeclareCtx, FocusState, ModalState},
        Button, Input, InputState, List, ListItem, TableCursor, TableSort,
    };
    use std::collections::{HashMap, HashSet};

    #[derive(Default)]
    pub struct State {
        pub focus: FocusState,
        pub pointer_pressed: bool,
        pub viewport: super::ratcn_viewport::Viewport,
        pub modals: ModalState,
        confirmations: HashMap<String, Confirmation>,
        pending_choice: Option<(String, String)>,
        pickers: HashMap<String, Picker>,
        pub tables: HashMap<String, TableView>,
        fields: HashMap<String, Editor>,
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
    }

    pub enum Message {
        Focus(FocusState),
        Activate(String),
        Query(String, InputState),
        Move(String, String),
        Select(String, String),
        ClearSearch(String),
        TableMove(String, TableCursor<String>),
        TablePick(String, String),
        TableColumn(String, usize),
        TableSort(String, TableSort),
        FieldEdit(String, Editor),
        FieldSubmit(String, String),
        DialogAnswer(String, bool),
    }

    impl State {
        pub fn register_confirmation(
            &mut self,
            id: &str,
            trigger: String,
            title: String,
            description: String,
        ) -> Result<(), String> {
            let dialog = Confirmation::new(id, title, description);
            if self.confirmations.contains_key(&trigger)
                || self
                    .confirmations
                    .values()
                    .any(|other| other.modal_id == dialog.modal_id)
            {
                return Err(String::from("duplicate confirmation dialog ID or trigger"));
            }
            self.confirmations.insert(trigger, dialog);
            Ok(())
        }

        pub fn confirmation_description(
            &mut self,
            id: &str,
            description: String,
        ) -> Result<(), String> {
            let modal_id = format!("$confirmation.{id}");
            let dialog = self
                .confirmations
                .values_mut()
                .find(|dialog| dialog.modal_id == modal_id)
                .ok_or("Unknown confirmation dialog")?;
            if description.chars().any(char::is_control) {
                return Err("Confirmation description must be single-line text".into());
            }
            dialog.description = description;
            Ok(())
        }

        pub fn reserved_confirmation_ids(&self) -> HashSet<String> {
            self.confirmations
                .values()
                .flat_map(|dialog| {
                    [
                        dialog.modal_id.clone(),
                        dialog.confirm_action.clone(),
                        dialog.cancel_action.clone(),
                    ]
                })
                .collect()
        }

        pub fn active_confirmation(&self) -> Option<&Confirmation> {
            let id = self.modals.top()?;
            self.confirmations
                .values()
                .find(|dialog| dialog.modal_id == id.as_str())
        }

        fn commit_choice(&mut self, picker_id: String, choice: String) {
            let picker = self.pickers.entry(picker_id).or_default();
            picker.cursor = Some(choice.clone());
            picker.selected = Some(choice);
        }

        fn activate(
            &mut self,
            action: String,
            source: String,
            choice: Option<(String, String)>,
            mouse: bool,
        ) -> String {
            if !mouse && self.viewport.reveal_before_activation(&source) {
                return String::new();
            }
            if let Some(dialog) = self.confirmations.get(&action) {
                self.focus = FocusState::intent([source]);
                let modal_id = dialog.modal_id.clone();
                self.modals
                    .open(modal_id.clone(), &mut self.focus)
                    .expect("confirmation opens with an empty modal stack");
                self.focus = FocusState::intent([modal_id, String::from("cancel")]);
                self.pending_choice = choice;
                return String::new();
            }
            if let Some((picker, choice)) = choice {
                self.commit_choice(picker, choice);
            }
            action
        }

        fn answer(&mut self, id: String, mut confirmed: bool) -> String {
            let Some(dialog) = self
                .active_confirmation()
                .filter(|dialog| dialog.modal_id == id)
            else {
                return String::new();
            };
            let confirm_action = dialog.confirm_action.clone();
            let cancel_action = dialog.cancel_action.clone();
            self.modals.close(&mut self.focus);
            if let Some((picker, choice)) = self.pending_choice.take() {
                confirmed &= self
                    .frames
                    .get(&picker)
                    .is_some_and(|frame| frame.selectable.contains(&choice));
                if confirmed {
                    self.commit_choice(picker, choice);
                }
            }
            if confirmed {
                confirm_action
            } else {
                cancel_action
            }
        }

        pub fn sync_field(&mut self, id: &str, value: &str, multiline: bool) {
            // Only a change from Ruby replaces the retained editor and caret.
            if !self
                .fields
                .get(id)
                .is_some_and(|field| field.matches(value, multiline))
            {
                self.fields
                    .insert(id.to_owned(), Editor::new(value, multiline));
            }
        }

        pub fn field(&self, id: &str) -> &Editor {
            self.fields.get(id).expect("initialized field")
        }

        pub fn valid_field_submit(&self, submit: &str) -> bool {
            submit != "quit"
                && !super::ratcn_field::private_event(submit)
                && !super::ratcn_table::private_event(submit)
                && !self
                    .confirmations
                    .values()
                    .any(|dialog| submit == dialog.confirm_action || submit == dialog.cancel_action)
        }

        pub fn table(&self, id: &str) -> Option<&TableView> {
            self.tables.get(id)
        }

        pub fn sort_focused_table(&mut self, column: usize) {
            if let Some(id) = self.focus.path().last() {
                if let Some(table) = self.tables.get_mut(id.as_str()) {
                    table.sort_column(column);
                }
            }
        }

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
            self.frames = frames;
        }

        fn focused_picker(&self) -> Option<(&str, &str)> {
            let (id, control) = self.focus.path().first()?.as_ref().split_once('.')?;
            matches!(control, "$query" | "$results" | "$clear_search").then_some((id, control))
        }

        pub fn reconcile_picker_focus(
            &mut self,
            id: &str,
            choices: &[(String, String)],
            disabled: &str,
        ) {
            let Some((picker, control)) = self.focused_picker() else {
                return;
            };
            if picker != id {
                return;
            }
            let query = self.query(id).value();
            let still_focusable = match control {
                "$clear_search" => !query.is_empty(),
                "$results" => {
                    let query = query.trim().to_lowercase();
                    let disabled: HashSet<_> = disabled.split_whitespace().collect();
                    choices.iter().any(|(choice, label)| {
                        !disabled.contains(choice.as_str()) && label.to_lowercase().contains(&query)
                    })
                }
                _ => true,
            };
            if !still_focusable {
                self.focus = FocusState::intent([format!("{id}.$query")]);
            }
        }

        pub fn clear_focused_search(&mut self) -> String {
            let Some((id, _)) = self.focused_picker() else {
                return String::new();
            };
            self.dispatch(Message::ClearSearch(id.to_owned()))
        }

        pub fn dispatch(&mut self, action: Message) -> String {
            self.dispatch_event(action, false)
        }

        pub fn dispatch_mouse(&mut self, action: Message) -> String {
            self.dispatch_event(action, true)
        }

        fn dispatch_event(&mut self, action: Message, mouse: bool) -> String {
            match action {
                Message::Focus(focus) => self.focus = focus,
                Message::DialogAnswer(id, confirmed) => return self.answer(id, confirmed),
                _ if self.modals.top().is_some() => {}
                Message::Activate(id) => return self.activate(id.clone(), id, None, mouse),
                Message::TableMove(id, cursor) => {
                    if let Some(table) = self.tables.get_mut(&id) {
                        table.cursor = Some(cursor);
                        if !self.pointer_pressed {
                            self.viewport.reveal(&id);
                        }
                    }
                }
                Message::TableColumn(id, column) => {
                    if let Some(table) = self.tables.get_mut(&id) {
                        table.column = Some(column);
                    }
                }
                Message::TableSort(id, sort) => {
                    if let Some(table) = self.tables.get_mut(&id) {
                        table.column = Some(sort.column);
                        table.sort = Some(sort);
                    }
                }
                Message::TablePick(id, row) => {
                    if !mouse && self.viewport.reveal_before_activation(&id) {
                        return String::new();
                    }
                    if let Some(table) = self
                        .tables
                        .get_mut(&id)
                        .filter(|table| table.ids.contains(&row))
                    {
                        table.cursor = Some(TableCursor::Row(row.clone()));
                        table.candidate = row;
                        return super::ratcn_table::pick_event(&id);
                    }
                }
                Message::FieldEdit(id, value) => {
                    if let Some(field) = self.fields.get_mut(&id) {
                        let changed = !field.same_text(&value);
                        *field = value;
                        self.focus = FocusState::intent([id.clone()]);
                        if !self.pointer_pressed {
                            self.viewport.reveal(&id);
                        }
                        if changed {
                            return super::ratcn_field::edit_event(&id);
                        }
                    }
                }
                Message::FieldSubmit(id, action)
                    if self.fields.contains_key(&id) && self.valid_field_submit(&action) =>
                {
                    return self.activate(action, id, None, mouse);
                }
                Message::Query(id, query) if self.frames.contains_key(&id) => {
                    self.focus = FocusState::intent([format!("{id}.$query")]);
                    if !self.pointer_pressed {
                        self.viewport.reveal(&format!("{id}.$query"));
                    }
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
                    if !self.pointer_pressed {
                        self.viewport.reveal(&format!("{id}.$results"));
                    }
                    self.pickers.entry(id).or_default().cursor = Some(choice);
                }
                Message::Select(id, choice)
                    if self
                        .frames
                        .get(&id)
                        .is_some_and(|frame| frame.visible.contains(&choice)) =>
                {
                    let action = format!("{id}.{choice}");
                    let source = format!("{id}.$results");
                    return self.activate(action, source, Some((id, choice)), mouse);
                }
                Message::ClearSearch(id)
                    if self.frames.contains_key(&id) && !self.query(&id).value().is_empty() =>
                {
                    self.focus = FocusState::intent([format!("{id}.$query")]);
                    self.viewport.reveal(&format!("{id}.$query"));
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
        choices: &[(String, String)],
        disabled: &str,
        row_limit: u16,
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
        let disabled: HashSet<_> = disabled.split_whitespace().collect();
        for (key, label) in choices {
            if !valid_id(key) || label.trim().is_empty() || label.chars().any(char::is_control) {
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
                items.push(ListItem::new(key.clone(), label.clone()).disabled(!enabled));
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
                let enabled = !frame.visible.is_empty() && area.width > 0;
                let cursor_id = id.clone();
                let select_id = id.clone();
                let move_id = id.clone();
                let action_id = id.clone();
                ctx.component(
                    list_id,
                    List::new(items)
                        .disabled(!enabled)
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
        if let Some(area) = rows.next() {
            let enabled = can_clear && area.width > 0;
            let action_id = id.clone();
            ctx.component(
                clear_id,
                Button::new("Clear search")
                    .disabled(!enabled)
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
