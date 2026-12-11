impl Render for EditorApp {
    fn render(&mut self, window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let locked = self.locked();
        let definition = &EDITORS[self.selected_model];
        let rows = if definition.columns.is_empty() { self.filtered(cx) } else { Vec::new() };
        let count = self.records.iter().filter(|record| record.model == definition.model).count();
        let width = if definition.columns.is_empty() { 280. } else if definition.columns.len() > 4 { 640. } else { 520. };
        let mut sidebar = div().w(px(width)).h_full().flex_shrink_0().flex().flex_col().gap_3().p_4()
            .border_r_1().border_color(cx.theme().border).child(div().text_lg().child(APP_TITLE));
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
        let mut list = div().id("record-list").flex_1().min_h_0().overflow_y_scroll().flex().flex_col().gap_1();
        for record in &rows {
            let id = record.id; let model = record.model;
            let selected = self.active_editor().and_then(|e| e.baseline.as_ref()).is_some_and(|r| r.model == model && r.id == id);
            list = list.child(Button::new(SharedString::from(format!("{model}-{id}"))).w_full().label(record.title()).selected(selected)
                .disabled(locked).on_click(cx.listener(move |app, _, window, cx| app.dispatch_action("open_selected", Some((model, id)), window, cx))));
        }
        if definition.columns.is_empty() && self.loaded && rows.is_empty() {
            list = list.child(div().p_3().text_color(cx.theme().muted_foreground).child(if count == 0 {
                format!("No {} yet. Create your first {}.", definition.plural.to_lowercase(), definition.singular.to_lowercase())
            } else { "No matching records.".into() }));
        }
        let listing = if let Some(table) = self.tables.get(definition.model) {
            div().id("record-browser").key_context("RecordBrowser").flex_1().min_h_0().flex().flex_col().gap_2()
                .child(div().flex_1().min_h_0().child(DataTable::new(table).accessibility_label(definition.plural)))
                .child(Button::new("open-selected").label("Open selected").disabled(!self.can_run_action("open_selected", cx))
                    .on_click(cx.listener(|app, _, window, cx| app.dispatch_action("open_selected", None, window, cx)))).into_any_element()
        } else { list.into_any_element() };
        sidebar = sidebar.child(Input::new(&self.search).id("search").disabled(locked))
            .child(Button::new("new-record").label(format!("New {}", definition.singular.to_lowercase())).primary().disabled(!self.can_run_action("new_record", cx))
                .on_click(cx.listener(|app, _, window, cx| app.dispatch_action("new_record", None, window, cx))))
            .child(listing)
            .child(Button::new("refresh-list").label("Refresh list").disabled(locked).on_click(cx.listener(|app, _, window, cx| app.load(window, cx))))
            .child(div().text_sm().text_color(cx.theme().muted_foreground).child(format!("{count} {}",
                if count == 1 { definition.singular.to_lowercase() } else { definition.plural.to_lowercase() })));
        if let Some(import) = IMPORT_SPEC {
            sidebar = sidebar.child(Button::new("import-csv").label(format!("Import {} CSV...", spec(import.model).plural.to_lowercase()))
                .disabled(!self.can_run_action("import_csv", cx)).on_click(cx.listener(|app, _, window, cx| app.dispatch_action("import_csv", None, window, cx))));
        }
        let mut main = div().flex_1().min_w_0().h_full().flex().flex_col().gap_4().p_5();
        if self.editors.is_empty() {
            main = main.child(div().flex_1().flex().flex_col().justify_center().items_center().gap_3()
                .child(div().text_xl().child("Choose a record to edit"))
                .child(div().text_color(cx.theme().muted_foreground).child("Or create a new one. Changes stay local until you save.")));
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
                    .child(div().flex().gap_2()
                        .child(Button::new("save-record").label("Save").primary().disabled(!self.can_run_action("save", cx)).on_click(cx.listener(|app, _, window, cx| app.dispatch_action("save", None, window, cx))))
                        .child(Button::new("revert-record").label("Revert").disabled(!self.can_run_action("revert", cx)).on_click(cx.listener(|app, _, window, cx| app.dispatch_action("revert", None, window, cx))))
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
        div().size_full().flex().bg(cx.theme().background).text_color(cx.theme().foreground).child(sidebar).child(main)
    }
}
