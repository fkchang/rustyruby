use gpui_kit::component::label::Label;

impl Render for EditorApp {
    fn render(&mut self, window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let locked = self.locked();
        let definition = &EDITORS[self.selected_model];
        let rows: Vec<_> = if definition.columns.is_empty() { self.matching_records(definition.model, cx).collect() } else { Vec::new() };
        let count = self.records.iter().filter(|record| record.model == definition.model).count();
        let visible = self.tables.get(definition.model).map_or(rows.len(), |table| table.read(cx).delegate().rows.len());
        let empty = self.record_empty_kind(count, visible);
        let resizable = self.resize_layout.is_some();
        let width = if definition.columns.is_empty() { 280. } else if definition.columns.len() > 4 { 640. } else { 520. };
        let mut sidebar = div().h_full().flex().flex_col().gap_3().p_4()
            .when(resizable, |pane| pane.w_full().min_w_0())
            .when(!resizable, |pane| pane.w(px(width)).flex_shrink_0().border_r_1().border_color(cx.theme().border))
            .child(Label::new(APP_TITLE).id("desktop-title").text_lg());
        if !ACTION_MENUS.is_empty() {
            sidebar = sidebar.child(div().flex().gap_2().children(ACTION_MENUS.iter().enumerate().map(|(index, menu)|
                render_menu_component(menu.component, ("desktop-menu", index).into(), menu.label,
                    action_items(cx.weak_entity(), Some(menu.actions), None)))));
        }
        if EDITORS.len() > 1 {
            sidebar = sidebar.child(TabBar::new("model-tabs").selected_index(self.selected_model)
                .children(EDITORS.iter().map(|editor| Tab::new().label(editor.plural)))
                .on_click(cx.listener(|app, index: &usize, window, cx| {
                    app.switch_model(*index, window, cx);
                })));
        }
        let listing = if let Some(table) = self.tables.get(definition.model) {
            div().id("record-browser").key_context("RecordBrowser EditableRecordTable").flex_1().min_h_0().flex().flex_col().gap_2()
                .on_action(cx.listener(|app, action: &SortRecordColumn, window, cx| app.sort_record_column(action.0, window, cx)))
                .child(div().flex_1().min_h_0().child(DataTable::new(table).accessibility_label(definition.plural)))
                .child(Button::new("open-selected").label("Open selected").disabled(!self.can_run_action("open_selected", cx))
                    .on_click(cx.listener(|app, _, window, cx| app.dispatch_action("open_selected", None, window, cx)))).into_any_element()
        } else if self.virtual_lists.contains_key(definition.model) {
            self.virtual_record_browser(definition, &rows, empty, window, cx)
        } else { self.fixed_record_list(definition, &rows, empty, window, cx) };
        let search = Input::new(&self.search).id("search").disabled(locked)
            .when_some(definition.search_label, |input, label| input.aria_label(label));
        sidebar = sidebar.child(div().flex().flex_col().gap_1()
            .children(definition.search_label.map(|label| Label::new(label).id("search-label")))
            .child(search))
            .when(definition.crud.create && empty != Some(EmptyKind::NoRecords), |pane| pane
                .child(Button::new("new-record").label(format!("New {}", definition.singular.to_lowercase())).primary().disabled(!self.can_run_action("new_record", cx))
                    .on_click(cx.listener(|app, _, window, cx| app.dispatch_action("new_record", None, window, cx)))))
            .child(listing)
            .children(definition.report.filter(|_| self.records_ready)
                .map(|report| self.render_report(definition.model, report, cx)))
            .child(Button::new("refresh-list").label("Refresh list").disabled(locked).on_click(cx.listener(|app, _, window, cx| app.load(window, cx))))
            .when(self.records_ready && definition.report.is_none() && empty != Some(EmptyKind::NoRecords), |pane| pane
                .child(div().text_sm().text_color(cx.theme().muted_foreground).child(format!("{count} {}",
                    if count == 1 { definition.singular.to_lowercase() } else { definition.plural.to_lowercase() }))));
        if let Some(import) = IMPORT_SPEC {
            sidebar = sidebar.child(Button::new("import-csv").label(format!("Import {} CSV...", spec(import.model).plural.to_lowercase()))
                .disabled(!self.can_run_action("import_csv", cx)).on_click(cx.listener(|app, _, window, cx| app.dispatch_action("import_csv", None, window, cx))));
        }
        let mut main = div().min_w_0().h_full().flex().flex_col().gap_4().p_5()
            .when(resizable, |pane| pane.w_full())
            .when(!resizable, |pane| pane.flex_1());
        if self.editors.is_empty() {
            let body = self.records_ready.then(|| render_empty_component("empty", "no-editor-empty".into(),
                EmptyRequest { title: "No editor open".into(),
                    description: "Record details and drafts appear here when you open or create a record.".into(),
                    content: None, action: None }, window, cx));
            main = main.child(div().flex_1().min_h_0().children(body));
        } else {
            let index = self.editors.iter().position(|e| Some(e.key) == self.active).unwrap_or(0);
            main = main.child(TabBar::new("editor-tabs").selected_index(index)
                .children(self.editors.iter().map(|editor| Tab::new().label(editor.title(cx))))
                .on_click(cx.listener(|app, index: &usize, _, cx| {
                    if app.pending.is_none() { app.active = app.editors.get(*index).map(|e| e.key); cx.notify(); }
                })));
            if let Some(editor) = self.active_editor() {
                let dirty = editor.dirty(cx);
                let definition = spec(editor.model(cx));
                main = main.child(div().flex().items_center().justify_between()
                    .child(div().text_lg().child(if editor.baseline.is_none() { format!("New {}", definition.singular.to_lowercase()) } else { format!("{} details", definition.singular) }))
                    .child(div().text_sm().text_color(cx.theme().muted_foreground).child(if dirty { "Unsaved changes" } else { "Saved" })))
                    .child(div().id("form-scroll").flex_1().min_h_0().overflow_y_scroll().child(editor.view.clone()))
                    .children(definition.details.zip(editor.baseline.as_ref()).map(|(component, record)|
                        saved_record_details(component, &record.values, cx)))
                    .child(div().flex().gap_2()
                        .when(editor.writable(cx), |row| row
                            .child(Button::new("save-record").label("Save").primary().disabled(!self.can_run_action("save", cx)).on_click(cx.listener(|app, _, window, cx| app.dispatch_action("save", None, window, cx))))
                            .child(Button::new("revert-record").label("Revert").disabled(!self.can_run_action("revert", cx)).on_click(cx.listener(|app, _, window, cx| app.dispatch_action("revert", None, window, cx)))))
                        .when(definition.crud.delete && editor.baseline.is_some(), |row| row
                            .child(Button::new("delete-record").label("Delete record").danger().disabled(!self.can_run_action("delete_record", cx))
                                .on_click(cx.listener(|app, _, window, cx| app.dispatch_action("delete_record", None, window, cx)))))
                        .child(Button::new("close-editor").label("Close tab").disabled(!self.can_run_action("close_tab", cx)).on_click(cx.listener(|app, _, window, cx| app.dispatch_action("close_tab", None, window, cx)))));
            }
        }
        if self.error {
            main = main.child(render_display_component(FEEDBACK_COMPONENT, "app-error".into(),
                &DisplayValue { title: "Action could not be completed".into(), text: self.status.clone(), tone: Tone::Danger }, window, cx));
        } else { main = main.child(div().text_sm().text_color(cx.theme().muted_foreground).child(self.status.clone())); }
        if let Some(import) = IMPORT_SPEC {
            if self.activity.running || self.activity.total > 0 {
                main = main.child(render_activity_component(import.progress, &self.activity, window, cx));
                if self.activity.running {
                    main = main.child(div().flex().gap_2().items_center()
                        .child(render_activity_component(import.spinner, &self.activity, window, cx))
                        .child(Button::new("cancel-import").label("Cancel import").on_click(cx.listener(|app, _, window, cx| app.cancel_import(window, cx)))));
                }
            }
        }
        if !self.loaded && !self.busy {
            main = main.child(Button::new("retry-load").label("Retry loading").on_click(cx.listener(|app, _, window, cx| app.load(window, cx))));
        }
        div().size_full().flex().bg(cx.theme().background).text_color(cx.theme().foreground)
            .child(self.render_regions(sidebar.into_any_element(), main.into_any_element()))
    }
}

fn saved_record_details(component: &str, values: &Values, cx: &App) -> impl IntoElement {
    let details = record_details(component, values);
    let highlights = record_highlights(component, values);
    let details = (!details.is_empty()).then(|| div().id("saved-record-details").flex().flex_col().gap_1()
        .child(Label::new("Saved values").id("saved-record-heading"))
        .children(details.into_iter().enumerate()
            .map(|(index, (label, value))| Label::new(format!("{label}: {value}")).id(("saved-record-detail", index)))));
    let warnings = (!highlights.is_empty()).then(|| div().id("saved-record-warnings").flex().flex_col().gap_1()
        .role(Role::Group).aria_label("Record warnings")
        .children(highlights.into_iter().enumerate().map(|(index, (label, tone))| {
            let color = match tone {
                Tone::Neutral => cx.theme().muted_foreground,
                Tone::Info => cx.theme().info,
                Tone::Success => cx.theme().success,
                Tone::Warning => cx.theme().warning,
                Tone::Danger => cx.theme().danger,
            };
            use gpui_kit::component::badge::Badge;
            div().flex().items_center().gap_2()
                .child(Badge::new().dot().color(color).child(div().size(px(6.))))
                .child(Label::new(label).id(("saved-record-highlight", index)))
        })));
    div().flex().flex_col().gap_2().children(details).children(warnings)
}

impl EditorApp {
    fn fixed_record_list(&self, definition: &'static EditorSpec, rows: &[&Record], empty: Option<EmptyKind>,
        window: &mut Window, cx: &mut Context<Self>) -> AnyElement {
        let locked = self.locked();
        let mut list = div().id("record-list").flex_1().min_h_0().overflow_y_scroll().flex().flex_col().gap_1();
        for record in rows {
            let id = record.id; let model = record.model;
            let selected = self.active_editor().and_then(|e| e.baseline.as_ref()).is_some_and(|r| r.model == model && r.id == id);
            list = list.child(Button::new(SharedString::from(format!("{model}-{id}"))).w_full().label(record.title()).selected(selected)
                .disabled(locked).on_click(cx.listener(move |app, _, window, cx| app.dispatch_action("open_selected", Some((model, id)), window, cx))));
        }
        if let Some(kind) = empty {
            let (component, id, request) = self.record_empty_request(definition, kind, cx.weak_entity(), cx);
            list = list.child(render_empty_component(component, id.into(), request, window, cx));
        }
        list.into_any_element()
    }
}
