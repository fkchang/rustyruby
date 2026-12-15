mod ratcn_viewport {
    use super::ratcn_panel::{searchable, Message, SearchFrame, State};
    use ratatui::{
        layout::Rect,
        widgets::{Paragraph, Scrollbar, ScrollbarOrientation, ScrollbarState, StatefulWidget},
    };
    use ratcn::{
        runtime::{DeclareCtx, FocusState},
        Checkbox,
    };
    use std::{collections::HashMap, ops::Range};

    #[derive(Default)]
    pub struct Viewport {
        area: Rect,
        height: u16,
        offset: u16,
        spans: HashMap<String, Range<u16>>,
        focus: FocusState,
    }

    impl Viewport {
        fn prepare(
            &mut self,
            area: Rect,
            height: u16,
            spans: HashMap<String, Range<u16>>,
            focus: &FocusState,
            defer_reveal: bool,
        ) {
            let id = focus.path().last().map(|leaf| leaf.as_str());
            let moved = id.is_some_and(|id| self.spans.get(id) != spans.get(id));
            let reveal = self.area != area || &self.focus != focus || moved;
            self.area = area;
            self.height = height;
            self.offset = self.offset.min(self.max_offset());
            self.spans = spans;
            self.focus = focus.clone();
            if !defer_reveal && reveal {
                if let Some(id) = id {
                    self.reveal(id);
                }
            }
        }

        fn max_offset(&self) -> u16 {
            self.height.saturating_sub(self.area.height)
        }

        pub fn page(&mut self, forward: bool) {
            self.offset = if forward {
                self.offset
                    .saturating_add(self.area.height)
                    .min(self.max_offset())
            } else {
                self.offset.saturating_sub(self.area.height)
            };
        }

        /// Reveal a clipped action and consume the first activation.
        pub fn reveal_before_activation(&mut self, id: &str) -> bool {
            if self.area.is_empty() {
                return true;
            }
            if !self.spans.get(id).is_some_and(|rows| {
                rows.start < self.offset || rows.end > self.offset.saturating_add(self.area.height)
            }) {
                return false;
            }
            self.reveal(id);
            true
        }

        pub fn reveal(&mut self, id: &str) {
            if self.area.is_empty() {
                return;
            }
            if let Some(rows) = self.spans.get(id) {
                self.offset = self
                    .offset
                    .clamp(rows.end.saturating_sub(self.area.height), rows.start)
                    .min(self.max_offset());
            }
        }

        fn draw(
            &self,
            ctx: &mut DeclareCtx<'_, State, Message>,
            body: impl FnOnce(&mut DeclareCtx<'_, State, Message>),
        ) {
            if self.max_offset() == 0 {
                body(ctx);
                return;
            }
            let gutter = u16::from(self.area.width > 1);
            let content = Rect {
                width: self.area.width - gutter,
                ..self.area
            };
            ctx.viewport(content, self.height, self.offset, body);
            if gutter > 0 {
                let track = Rect::new(content.right(), self.area.y, 1, self.area.height);
                let mut scroll = ScrollbarState::new(usize::from(self.max_offset()) + 1)
                    .position(usize::from(self.offset))
                    .viewport_content_length(usize::from(self.area.height));
                ctx.paint(move |ctx| {
                    ctx.with_buffer(track, |area, buffer| {
                        Scrollbar::new(ScrollbarOrientation::VerticalRight)
                            .begin_symbol(None)
                            .end_symbol(None)
                            .render(area, buffer, &mut scroll);
                    })
                });
            }
        }
    }

    #[derive(Default)]
    pub struct Panel {
        pub error: Option<String>,
        pub rows: Vec<Row>,
    }

    pub enum Row {
        Text(String),
        Button(String, String),
        Checkbox(String, String, bool),
        Input(String, String, String, String),
        TextArea(String, String, String, i64),
        Table(super::ratcn_table::Model),
        Search(String, Vec<(String, String)>, String),
    }

    fn list_height(choices: usize, screen_height: u16) -> u16 {
        (choices.clamp(1, 6) as u16).min(screen_height.max(1))
    }

    fn textarea_height(requested: i64, screen_height: u16) -> u16 {
        requested.clamp(1, i64::from(screen_height.max(1))) as u16
    }

    impl Panel {
        pub fn layout(&self, area: Rect, state: &mut State) -> Result<(), String> {
            // Match Ratcn's pinned logical viewport limit before calling it.
            const MAX_VIEWPORT_CELLS: usize = 262_144;
            let height: usize = self
                .rows
                .iter()
                .map(|row| match row {
                    Row::Search(_, choices, _) => {
                        2 + usize::from(list_height(choices.len(), area.height))
                    }
                    Row::TextArea(_, _, _, rows) => {
                        usize::from(textarea_height(*rows, area.height))
                    }
                    Row::Table(table) => usize::from(table.height(area.height)),
                    _ => 1,
                })
                .sum();
            let overflow = height > usize::from(area.height);
            let width = usize::from(area.width) - usize::from(overflow && area.width > 1);
            if height > usize::from(u16::MAX)
                || (overflow && height.saturating_mul(width) > MAX_VIEWPORT_CELLS)
            {
                return Err(String::from(
                    "panel exceeds Ratcn's scrolling limit (262,144 cells or 65,535 rows)",
                ));
            }

            let modal = state.modals.top().is_some();
            let mut spans = HashMap::new();
            let mut first = None;
            let mut y = 0;
            for row in &self.rows {
                match row {
                    Row::Text(_) => y += 1,
                    Row::Button(id, _) | Row::Checkbox(id, _, _) => {
                        first.get_or_insert_with(|| id.clone());
                        spans.insert(id.clone(), y..y + 1);
                        y += 1;
                    }
                    Row::Input(id, value, _, submit) => {
                        if value.chars().any(char::is_control) || !state.valid_field_submit(submit)
                        {
                            return Err(format!("input {id:?} needs a single-line value and a permitted submit action"));
                        }
                        if spans.insert(id.clone(), y..y + 1).is_some() {
                            return Err(format!("reserved, empty or duplicate control ID: {id:?}"));
                        }
                        state.sync_field(id, value, false);
                        first.get_or_insert_with(|| id.clone());
                        y += 1;
                    }
                    Row::TextArea(id, value, _, rows) => {
                        if !(1..=i64::from(u16::MAX)).contains(rows)
                            || value
                                .chars()
                                .any(|ch| ch.is_control() && !matches!(ch, '\n' | '\t'))
                        {
                            return Err(format!("textarea {id:?} needs a positive row count and text without control characters other than newline and tab"));
                        }
                        let end = y + textarea_height(*rows, area.height);
                        if spans.insert(id.clone(), y..end).is_some() {
                            return Err(format!("reserved, empty or duplicate control ID: {id:?}"));
                        }
                        state.sync_field(id, value, true);
                        first.get_or_insert_with(|| id.clone());
                        y = end;
                    }
                    Row::Table(table) => {
                        table.prepare(state)?;
                        first.get_or_insert_with(|| table.id.clone());
                        let end = y + table.height(area.height);
                        spans.insert(table.id.clone(), y..end);
                        y = end;
                    }
                    Row::Search(id, choices, disabled) => {
                        if !modal {
                            state.reconcile_picker_focus(id, choices, disabled);
                        }
                        let query = format!("{id}.$query");
                        first.get_or_insert_with(|| query.clone());
                        spans.insert(query, y..y + 1);
                        y += 1;
                        let end = y + list_height(choices.len(), area.height);
                        spans.insert(format!("{id}.$results"), y..end);
                        spans.insert(format!("{id}.$clear_search"), end..end + 1);
                        y = end + 1;
                    }
                }
            }
            if !modal && state.focus.path().is_empty() && !state.focus.is_none() {
                if let Some(id) = first {
                    state.focus = FocusState::intent([id]);
                }
            }
            state.viewport.prepare(
                area,
                height as u16,
                spans,
                &state.focus,
                modal || state.pointer_pressed,
            );
            Ok(())
        }

        pub fn render(
            &self,
            ctx: &mut DeclareCtx<'_, State, Message>,
            searches: &mut HashMap<String, SearchFrame>,
            invalid: &mut Option<String>,
        ) {
            let mut ids = ctx.state().reserved_confirmation_ids();
            let screen_height = ctx.area().height;
            ctx.state().viewport.draw(ctx, |ctx| {
                let mut areas = ctx.area().rows();
                for row in &self.rows {
                    match row {
                        Row::Text(label) => {
                            if let Some(area) = areas.next() {
                                ctx.paint_widget(Paragraph::new(label.clone()), area);
                            }
                        }
                        Row::Button(id, label) | Row::Checkbox(id, label, _) => {
                            if id.is_empty() || id == "quit" || !ids.insert(id.clone()) {
                                *invalid = Some(format!(
                                    "reserved, empty or duplicate control ID: {id:?}"
                                ));
                                continue;
                            }
                            let Some(area) = areas.next() else {
                                continue;
                            };
                            let action = id.clone();
                            if let Row::Checkbox(_, _, checked) = row {
                                let checked = *checked;
                                ctx.component(
                                    id.clone(),
                                    Checkbox::new(label.clone()).checked(
                                        move |_| checked,
                                        move |_| Message::Activate(action.clone()),
                                    ),
                                    area,
                                );
                            } else {
                                ctx.component(
                                    id.clone(),
                                    ratcn::Button::new(label.clone())
                                        .on_press(move || Message::Activate(action.clone())),
                                    area,
                                );
                            }
                        }
                        Row::Input(id, _, _, _) | Row::TextArea(id, _, _, _) => {
                            if id.is_empty()
                                || id == "quit"
                                || !ids.insert(id.clone())
                                || !ids.insert(super::ratcn_field::edit_event(id))
                            {
                                *invalid = Some(format!(
                                    "reserved, empty or duplicate control ID: {id:?}"
                                ));
                                continue;
                            }
                            if let Some(mut area) = areas.next() {
                                match row {
                                    Row::Input(_, _, placeholder, submit) => {
                                        super::ratcn_field::render(
                                            ctx,
                                            area,
                                            id,
                                            placeholder,
                                            submit,
                                        )
                                    }
                                    Row::TextArea(_, _, placeholder, rows) => {
                                        for _ in 1..textarea_height(*rows, screen_height) {
                                            if let Some(row) = areas.next() {
                                                area.height += row.height;
                                            }
                                        }
                                        super::ratcn_field::render_multiline(
                                            ctx,
                                            area,
                                            id,
                                            placeholder,
                                        );
                                    }
                                    _ => unreachable!(),
                                }
                            }
                        }
                        Row::Table(table) => {
                            if table.id.is_empty()
                                || table.id == "quit"
                                || !ids.insert(table.id.clone())
                                || !ids.insert(super::ratcn_table::pick_event(&table.id))
                            {
                                *invalid = Some(format!(
                                    "reserved, empty or duplicate control ID: {:?}",
                                    table.id
                                ));
                                continue;
                            }
                            if let Some(mut area) = areas.next() {
                                for _ in 1..table.height(screen_height) {
                                    if let Some(row) = areas.next() {
                                        area.height += row.height;
                                    }
                                }
                                table.render(ctx, area);
                            }
                        }
                        Row::Search(id, choices, disabled) => {
                            if let Err(reason) = searchable(
                                ctx,
                                &mut areas,
                                &mut ids,
                                searches,
                                id.clone(),
                                choices,
                                disabled,
                                list_height(choices.len(), screen_height),
                            ) {
                                *invalid = Some(reason);
                            }
                        }
                    }
                }
            });
        }
    }
}
