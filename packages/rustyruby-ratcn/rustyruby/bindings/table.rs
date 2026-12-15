mod ratcn_table {
    use super::ratcn_panel::{Message, State};
    use ratatui::{
        layout::{Constraint, Rect},
        widgets::Row,
    };
    use ratcn::{
        runtime::{DeclareCtx, KeyCode},
        ListItem, SortDirection, Table, TableCursor, TableSort,
    };
    use std::collections::{HashMap, HashSet};

    const PICK_PREFIX: &str = "$table.selected.";

    pub fn private_event(id: &str) -> bool {
        id.starts_with(PICK_PREFIX)
    }

    pub fn pick_event(id: &str) -> String {
        format!("{PICK_PREFIX}{id}")
    }

    #[derive(Default)]
    pub struct Records {
        rows: Vec<(String, Vec<String>)>,
        malformed: bool,
    }

    impl Records {
        pub fn start(&mut self, id: String) {
            self.rows.push((id, Vec::new()));
        }

        pub fn cell(&mut self, value: String) {
            if let Some((_, cells)) = self.rows.last_mut() {
                cells.push(value);
            } else {
                self.malformed = true;
            }
        }
    }

    pub struct Model {
        pub id: String,
        headings: Vec<String>,
        numeric: Vec<bool>,
        selected: String,
        records: Records,
    }

    #[derive(Default)]
    pub struct View {
        pub cursor: Option<TableCursor<String>>,
        pub column: Option<usize>,
        pub sort: Option<TableSort>,
        pub candidate: String,
        pub ids: HashSet<String>,
        pub columns: usize,
    }

    impl View {
        pub fn sort_column(&mut self, column: usize) {
            if column >= self.columns {
                return;
            }
            let direction = match self.sort {
                Some(sort)
                    if sort.column == column && sort.direction == SortDirection::Ascending =>
                {
                    SortDirection::Descending
                }
                _ => SortDirection::Ascending,
            };
            self.sort = Some(TableSort { column, direction });
            self.column = Some(column);
        }
    }

    impl Model {
        pub fn new(
            id: String,
            headings: String,
            numeric: String,
            selected: String,
            records: Records,
        ) -> Self {
            Self {
                id,
                headings: headings.split('\t').map(str::to_owned).collect(),
                numeric: numeric.bytes().map(|flag| flag == b'1').collect(),
                selected,
                records,
            }
        }

        pub fn height(&self, screen_height: u16) -> u16 {
            (1 + self.records.rows.len().clamp(1, 6) as u16).min(screen_height.max(1))
        }

        pub fn prepare(&self, state: &mut State) -> Result<(), String> {
            let columns = self.headings.len();
            if columns == 0 || columns != self.numeric.len() || self.records.malformed {
                return Err(format!(
                    "table {:?} needs columns and complete records",
                    self.id
                ));
            }
            let mut ids = HashSet::new();
            for (id, cells) in &self.records.rows {
                if id.trim().is_empty()
                    || id.chars().any(char::is_control)
                    || !ids.insert(id.clone())
                {
                    return Err(format!(
                        "invalid or duplicate row ID in table {:?}: {id:?}",
                        self.id
                    ));
                }
                if cells.len() != columns
                    || cells
                        .iter()
                        .any(|value| value.chars().any(char::is_control))
                    || cells
                        .iter()
                        .zip(&self.numeric)
                        .any(|(cell, numeric)| *numeric && cell.parse::<i64>().is_err())
                {
                    return Err(format!(
                        "invalid cells for row {id:?} in table {:?}",
                        self.id
                    ));
                }
            }
            let view = state.tables.entry(self.id.clone()).or_default();
            if matches!(&view.cursor, Some(TableCursor::Row(id)) if !ids.contains(id)) {
                view.cursor = None;
            }
            view.ids = ids;
            view.columns = columns;
            Ok(())
        }

        pub fn render(&self, ctx: &mut DeclareCtx<'_, State, Message>, area: Rect) {
            let mut order: Vec<_> = self.records.rows.iter().collect();
            if let Some(sort) = ctx.state().table(&self.id).and_then(|view| view.sort) {
                let column = sort.column;
                if column < self.numeric.len() {
                    order.sort_by(|(_, left), (_, right)| {
                        let cmp = if self.numeric[column] {
                            left[column]
                                .parse::<i64>()
                                .unwrap()
                                .cmp(&right[column].parse::<i64>().unwrap())
                        } else {
                            left[column].cmp(&right[column])
                        };
                        if sort.direction == SortDirection::Descending {
                            cmp.reverse()
                        } else {
                            cmp
                        }
                    });
                }
            }
            let items = order
                .into_iter()
                .map(|(id, _)| ListItem::new(id.clone(), id.clone()));
            let widths = self.headings.iter().map(|_| Constraint::Fill(1));
            let cells: HashMap<_, _> = self.records.rows.iter().cloned().collect();
            let selection = (!self.selected.is_empty()).then(|| self.selected.clone());
            let cursor_id = self.id.clone();
            let move_id = self.id.clone();
            let pick_id = self.id.clone();
            let column_id = self.id.clone();
            let move_column_id = self.id.clone();
            let sort_id = self.id.clone();
            let apply_sort_id = self.id.clone();

            let mut table = Table::new(items, widths)
                .paint_item(move |_, item| Row::new(cells[item.value].clone()))
                .item_focus(
                    move |state: &State| {
                        state.table(&cursor_id).and_then(|view| view.cursor.clone())
                    },
                    move |cursor, _| Message::TableMove(move_id.clone(), cursor),
                )
                .selection(
                    move |_| selection.clone(),
                    move |row| Message::TablePick(pick_id.clone(), row),
                )
                .column_focus(
                    move |state: &State| state.table(&column_id).and_then(|view| view.column),
                    move |column, _| Message::TableColumn(move_column_id.clone(), column),
                );
            if area.height >= 2 {
                table = table
                    .header(self.headings.iter().cloned())
                    .sort(
                        0..self.headings.len(),
                        move |state: &State| state.table(&sort_id).and_then(|view| view.sort),
                        move |sort| Message::TableSort(apply_sort_id.clone(), sort),
                    )
                    .sort_key(KeyCode::Char('s'));
            }
            ctx.component(self.id.clone(), table, area);
        }
    }
}
