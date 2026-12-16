use gpui_kit::component::table::{DataTable, TableState, TableDelegate, Column, ColumnSort, TableEvent};

#[derive(Clone, PartialEq, Action)]
#[action(namespace = editors, no_json)]
struct SortRecordColumn(usize);

struct RecordTable {
    definition: &'static EditorSpec,
    rows: Vec<Record>,
    all: Vec<Record>,
    sort: Option<(usize, ColumnSort)>,
    selected: Option<i64>,
    app: WeakEntity<EditorApp>,
}
impl RecordTable {
    fn label(&self, record: &Record, key: &str) -> String {
        let field = self.definition.fields.iter().find(|field| field.key == key).expect("declared column");
        match field.kind {
            FieldKind::Boolean => if record.values.flag(key) { "Yes" } else { "No" }.into(),
            FieldKind::Reference(model) => self.all.iter().find(|r| r.model == model && r.id.to_string() == record.values.text(key))
                .map(Record::title).unwrap_or_else(|| "Unavailable".into()),
            _ => record.values.text(key).into(),
        }
    }
    fn sort_rows(&mut self) {
        let Some((column, direction)) = self.sort else { self.rows.sort_by_key(|r| r.id); return; };
        let key = self.definition.columns[column];
        let field = self.definition.fields.iter().find(|f| f.key == key).unwrap();
        let labels: BTreeMap<i64, String> = self.rows.iter().map(|row| (row.id, self.label(row, key).to_lowercase())).collect();
        self.rows.sort_by(|left, right| {
            let order = match field.kind {
                FieldKind::Integer => left.values.text(key).parse::<i64>().expect("stored integer").cmp(&right.values.text(key).parse::<i64>().expect("stored integer")),
                FieldKind::Boolean => left.values.flag(key).cmp(&right.values.flag(key)),
                _ => labels[&left.id].cmp(&labels[&right.id]),
            }.then_with(|| left.id.cmp(&right.id));
            if direction == ColumnSort::Descending { order.reverse() } else { order }
        });
    }
}
impl TableDelegate for RecordTable {
    fn columns_count(&self, _: &App) -> usize { self.definition.columns.len() }
    fn rows_count(&self, _: &App) -> usize { self.rows.len() }
    fn column(&self, index: usize, _: &App) -> Column {
        let key = self.definition.columns[index];
        let field = self.definition.fields.iter().find(|f| f.key == key).unwrap();
        let numeric = self.definition.columns.iter().filter(|key| self.definition.fields.iter()
            .any(|field| field.key == **key && matches!(field.kind, FieldKind::Integer | FieldKind::Boolean))).count();
        let text_columns = self.definition.columns.len() - numeric;
        let width = if matches!(field.kind, FieldKind::Integer | FieldKind::Boolean) { 100. }
            else { ((484. - numeric as f32 * 100.) / text_columns.max(1) as f32).max(120.) };
        let sort = self.sort.filter(|(column, _)| *column == index).map_or(ColumnSort::Default, |(_, direction)| direction);
        Column::new(key, field.label).width(width).sort(sort)
    }
    fn render_td(&mut self, row: usize, column: usize, window: &mut Window, cx: &mut Context<TableState<Self>>) -> impl IntoElement {
        let key = self.definition.columns[column];
        let text = self.label(&self.rows[row], key);
        if let Some(style) = self.definition.column_styles.iter().find(|style| style.key == key) {
            let tone = style.tones.iter().find(|(value, _)| *value == text).map(|(_, tone)| *tone).unwrap_or(Tone::Neutral);
            return render_display_component(style.component, ("cell-presentation", column).into(), &DisplayValue { title: String::new(), text, tone }, window, cx);
        }
        div().child(text).into_any_element()
    }
    fn cell_label(&self, row: usize, column: usize, _: &App) -> Option<SharedString> {
        Some(self.label(&self.rows[row], self.definition.columns[column]).into())
    }
    fn render_empty(&mut self, window: &mut Window, cx: &mut Context<TableState<Self>>) -> impl IntoElement {
        let Some(entity) = self.app.upgrade() else { return div().into_any_element(); };
        let app = entity.read(cx);
        let total = self.all.iter().filter(|record| record.model == self.definition.model).count();
        let Some(kind) = app.record_empty_kind(total, self.rows.len()) else { return div().into_any_element(); };
        let (component, id, request) = app.record_empty_request(self.definition, kind, self.app.clone(), cx);
        render_empty_component(component, id.into(), request, window, cx)
    }
    fn context_menu(&mut self, row: usize, menu: gpui_kit::component::menu::PopupMenu, _: &mut Window,
        cx: &mut Context<TableState<Self>>) -> gpui_kit::component::menu::PopupMenu {
        let Some(record) = self.rows.get(row) else { return menu; };
        let Some(configuration) = CONTEXT_MENUS.iter().find(|item| item.model == record.model) else { return menu; };
        let target = (record.model, record.id);
        build_context_menu_component(configuration.component, menu, action_items(self.app.clone(), Some(configuration.actions), Some(target)), cx)
    }
    fn perform_sort(&mut self, column: usize, direction: ColumnSort, _: &mut Window, cx: &mut Context<TableState<Self>>) {
        self.sort = if direction == ColumnSort::Default { None } else { Some((column, direction)) };
        self.sort_rows();
        let weak = cx.weak_entity();
        cx.defer(move |cx| {
            let _ = weak.update(cx, |table, cx| {
                let position = table.delegate().selected.and_then(|id| table.delegate().rows.iter().position(|row| row.id == id));
                if let Some(position) = position { table.set_selected_row(position, cx); }
                else { table.clear_selection(cx); }
                cx.notify();
            });
        });
        cx.notify();
    }
}

impl EditorApp {
    fn sort_record_column(&mut self, index: usize, window: &mut Window, cx: &mut Context<Self>) {
        if self.locked() || window.has_active_dialog(cx) { return; }
        let model = EDITORS[self.selected_model].model;
        let Some(table) = self.tables.get(model) else { return; };
        if !table.focus_handle(cx).contains_focused(window, cx) { return; }
        table.update(cx, |table, cx| {
            if index >= table.delegate().definition.columns.len() { return; }
            let direction = match table.delegate().sort {
                Some((column, ColumnSort::Descending)) if column == index => ColumnSort::Ascending,
                Some((column, ColumnSort::Ascending)) if column == index => ColumnSort::Default,
                _ => ColumnSort::Descending,
            };
            table.delegate_mut().perform_sort(index, direction, window, cx);
            table.refresh(cx);
            table.scroll_to_col(index, cx);
        });
    }

    fn focus_selected_table_record(&self, window: &mut Window, cx: &mut Context<Self>) {
        let Some((model, id)) = self.action_target(None, cx) else { return; };
        let Some(table) = self.tables.get(model) else { return; };
        let Some(position) = table.read(cx).delegate().rows.iter().position(|row| row.id == id) else { return; };
        table.update(cx, |table, cx| {
            if table.selected_row() != Some(position) { table.set_selected_row(position, cx); }
            table.scroll_to_row(position, cx);
        });
        table.focus_handle(cx).focus(window, cx);
    }

    fn switch_model(&mut self, index: usize, window: &mut Window, cx: &mut Context<Self>) {
        if self.locked() || index >= EDITORS.len() { return; }
        self.selected_model = index;
        let placeholder = if EDITORS[index].search_label.is_some() { "" } else { "Search records" };
        self.search.update(cx, |input, cx| {
            input.set_value("", window, cx);
            input.set_placeholder(placeholder, window, cx);
        });
        self.refresh_tables(cx);
        let model = EDITORS[index].model;
        self.selected_record = self.tables.get(model).and_then(|table| table.read(cx).delegate().selected)
            .or_else(|| self.virtual_lists.get(model).and_then(|list| list.selected)).map(|id| (model, id));
        cx.notify();
    }
    fn setup_tables(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        for definition in EDITORS.iter().filter(|definition| !definition.columns.is_empty()) {
            let model = definition.model;
            let app = cx.weak_entity();
            let table = cx.new(|cx| TableState::new(RecordTable { definition, rows: Vec::new(), all: Vec::new(), sort: None, selected: None, app }, window, cx));
            self._subscriptions.push(cx.subscribe_in(&table, window, move |app, table, event, window, cx| {
                match event {
                    TableEvent::SelectRow(index) | TableEvent::DoubleClickedRow(index) => {
                        let record = table.read(cx).delegate().rows.get(*index).cloned();
                        if let Some(record) = record {
                            table.update(cx, |table, _| table.delegate_mut().selected = Some(record.id));
                            if EDITORS[app.selected_model].model == model {
                                app.selected_record = Some((model, record.id));
                            }
                            if matches!(event, TableEvent::DoubleClickedRow(_)) {
                                app.dispatch_action("open_selected", Some((model, record.id)), window, cx);
                            }
                        }
                    }
                    TableEvent::ClearSelection => {
                        let delegate = table.read(cx).delegate();
                        let hidden_selection = delegate.selected.is_some_and(|id|
                            !delegate.rows.iter().any(|row| row.id == id) &&
                                delegate.all.iter().any(|row| row.model == model && row.id == id));
                        if hidden_selection { return; }
                        table.update(cx, |table, _| table.delegate_mut().selected = None);
                        if app.selected_record.is_some_and(|(kind, _)| kind == model) { app.selected_record = None; }
                    }
                    _ => {}
                }
                cx.notify();
            }));
            self.tables.insert(model, table);
        }
    }

    fn refresh_tables(&self, cx: &mut Context<Self>) {
        for (model, table) in &self.tables {
            let rows = self.filtered_model(model, cx);
            table.update(cx, |table, cx| {
                let delegate = table.delegate_mut(); delegate.rows = rows; delegate.all = self.records.clone(); delegate.sort_rows();
                let selected = delegate.selected.and_then(|id| delegate.rows.iter().position(|record| record.id == id));
                table.refresh(cx);
                if let Some(index) = selected { table.set_selected_row(index, cx); } else { table.clear_selection(cx); }
                cx.notify();
            });
        }
    }
}
