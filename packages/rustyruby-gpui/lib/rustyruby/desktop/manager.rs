struct EditorApp {
    records: Vec<Record>,
    selected_model: usize,
    editors: Vec<EditorSession>,
    resize_layout: Option<Box<dyn ResizableControl>>,
    active: Option<u64>,
    next_key: u64,
    search: Entity<InputState>,
    reports: BTreeMap<&'static str, ReportState>,
    tables: BTreeMap<&'static str, Entity<TableState<RecordTable>>>,
    selected_record: Option<(&'static str, i64)>,
    virtual_lists: BTreeMap<&'static str, VirtualRecordList>,
    database: Result<Database, DbError>,
    database_path: String,
    task: Option<Task<()>>,
    prompt_task: Option<Task<()>>,
    pending: Option<Intent>,
    quit_requested: bool,
    exit_ready: bool,
    busy: bool,
    picking_file: bool,
    preparing_review: bool,
    review: Option<OpenImportReview>,
    palette_dialog: Option<DialogId>,
    activity: Activity,
    import_cancel: Option<std::sync::Arc<std::sync::atomic::AtomicBool>>,
    progress_task: Option<Task<()>>,
    import_picker: Option<Task<()>>,
    loaded: bool,
    records_ready: bool,
    status: String,
    error: bool,
    _subscriptions: Vec<Subscription>,
}

impl EditorApp {
    fn new(path: String, window: &mut Window, cx: &mut Context<Self>) -> Self {
        let placeholder = if EDITORS[0].search_label.is_some() { "" } else { "Search records" };
        let search = cx.new(|cx| InputState::new(window, cx).placeholder(placeholder));
        let subscription = cx.subscribe(&search, |app, _, event: &InputEvent, cx| {
            if matches!(event, InputEvent::Change) { app.reset_virtual_search_scroll(); }
            app.refresh_tables(cx);
            cx.notify();
        });
        let weak = cx.weak_entity();
        window.on_window_should_close(cx, move |window, cx| {
            let _ = weak.update(cx, |app, cx| app.request_intent(Intent::Quit, window, cx));
            false
        });
        route_desktop_actions(cx.weak_entity(), window.window_handle(), cx);
        let resize_layout = RESIZABLE_COMPONENT.map(|component| create_resizable_component(component, cx));
        let virtual_lists = VIRTUAL_LISTS.iter().map(|spec| (spec.model, VirtualRecordList::new(spec, cx))).collect();
        let mut app = Self { records: Vec::new(), selected_model: 0, editors: Vec::new(), active: None, next_key: 0,
            search, reports: BTreeMap::new(), tables: BTreeMap::new(), selected_record: None, virtual_lists, database: Database::start(path.clone()), database_path: path, task: None, prompt_task: None, pending: None,
            quit_requested: false, exit_ready: false, busy: false, loaded: false, picking_file: false, preparing_review: false, review: None,
            palette_dialog: None,
            resize_layout, records_ready: false,
            activity: Activity::default(), import_cancel: None, progress_task: None, import_picker: None,
            status: "Loading records...".into(), error: false, _subscriptions: vec![subscription] };
        app.setup_tables(window, cx); app.load(window, cx);
        app
    }

    fn locked(&self) -> bool { self.busy || self.pending.is_some() || self.picking_file || self.review.is_some() }
    fn active_editor(&self) -> Option<&EditorSession> { self.editors.iter().find(|e| Some(e.key) == self.active) }

    #[cfg(test)]
    fn filtered(&self, cx: &App) -> Vec<Record> {
        self.filtered_model(EDITORS[self.selected_model].model, cx)
    }

    fn filtered_model(&self, model: &str, cx: &App) -> Vec<Record> {
        self.matching_records(model, cx).cloned().collect()
    }

    fn matching_records<'a>(&'a self, model: &'a str, cx: &App) -> impl Iterator<Item = &'a Record> {
        let query = self.search.read(cx).value().trim().to_lowercase();
        self.records.iter().filter(move |record| record.model == model && self.record_matches_filters(record, &query))
    }

    fn record_matches_filters(&self, record: &Record, query: &str) -> bool {
        self.record_matches_query(record, query) && spec(record.model).report.is_none_or(|report|
            report_includes(report.component, &record.values, self.report_state(record.model).mode.key()))
    }

    fn record_matches_query(&self, record: &Record, query: &str) -> bool {
        let definition = spec(record.model);
        query.is_empty() || definition.fields.iter()
            .filter(|field| definition.search_fields.is_none_or(|keys| keys.contains(&field.key)))
            .any(|field| match field.kind {
                FieldKind::Boolean => definition.search_fields.is_some() && record.values.flag(field.key).to_string().contains(query),
                FieldKind::Reference(model) => record.values.text(field.key).parse::<i64>().ok().is_some_and(|id|
                    self.records.iter().any(|other| other.model == model && other.id == id && other.title().to_lowercase().contains(query))),
                _ => record.values.text(field.key).to_lowercase().contains(query),
            })
    }

    fn load(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        if self.locked() { return; }
        if !self.loaded && self.error { self.database = Database::start(self.database_path.clone()); }
        self.records_ready = false;
        self.status = if self.loaded { "Refreshing records..." } else { "Loading records..." }.into();
        self.begin_request(Command::List, Vec::new(), None, window, cx);
    }

    fn new_record(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        if self.locked() || !self.loaded { return; }
        self.add_editor(EDITORS[self.selected_model].model, None, window, cx);
    }

    fn open_record(&mut self, model: &'static str, id: i64, window: &mut Window, cx: &mut Context<Self>) {
        if self.locked() { return; }
        if let Some(editor) = self.editors.iter().find(|e| e.baseline.as_ref().is_some_and(|r| r.model == model && r.id == id)) {
            self.active = Some(editor.key); cx.notify(); return;
        }
        if let Some(record) = self.records.iter().find(|record| record.model == model && record.id == id).cloned() {
            self.add_editor(model, Some(record), window, cx);
        }
    }

    fn add_editor(&mut self, model: &'static str, baseline: Option<Record>, window: &mut Window, cx: &mut Context<Self>) {
        let definition = spec(model);
        if baseline.is_none() && !definition.crud.create { return; }
        self.next_key += 1;
        let key = self.next_key;
        let view = cx.new(|cx| EditorView::new(definition, self.records.clone(), window, cx));
        if let Some(record) = &baseline { view.update(cx, |view, cx| view.load_values(&record.values, window, cx)); }
        let subscription = cx.observe(&view, |_, _, cx| cx.notify());
        self.editors.push(EditorSession { key, view: view.clone(), baseline, _subscription: subscription });
        self.active = Some(key);
        self.sync_editing(cx);
        self.status = String::new(); self.error = false;
        view.update(cx, |view, cx| view.focus_first(window, cx));
        cx.notify();
    }

    fn revert_active(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        if self.locked() { return; }
        if let Some(editor) = self.active_editor() {
            let values = editor.baseline.as_ref().map(|r| r.values.clone())
                .unwrap_or_else(|| Values::defaults(spec(editor.model(cx))));
            editor.view.update(cx, |view, cx| view.load_values(&values, window, cx));
        }
        self.status = "Changes reverted.".into(); self.error = false; cx.notify();
    }

    fn save_active(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        if self.locked() { return; }
        if let Some(key) = self.active { self.save_keys(vec![key], None, window, cx); }
    }

    fn save_keys(&mut self, keys: Vec<u64>, after: Option<Intent>, window: &mut Window, cx: &mut Context<Self>) {
        let mut changed_keys = Vec::new();
        let mut changes = Vec::new();
        for key in keys {
            let Some(editor) = self.editors.iter().find(|e| e.key == key) else { continue; };
            if !editor.dirty(cx) || !editor.writable(cx) { continue; }
            let values = editor.view.read(cx).values();
            if !values.valid(spec(editor.model(cx))) {
                self.active = Some(key); self.status = "Fix the highlighted fields before saving.".into(); self.error = true;
                self.sync_editing(cx); cx.notify(); return;
            }
            changes.push(Change { model: editor.model(cx), before: editor.baseline.clone(), values });
            changed_keys.push(key);
        }
        if changes.is_empty() {
            if let Some(intent) = after { self.finish_intent(intent, window, cx); }
            return;
        }
        self.status = "Saving...".into();
        self.begin_request(Command::Save(changes), changed_keys, after, window, cx);
    }

    fn sync_editing(&self, cx: &mut Context<Self>) {
        for editor in &self.editors {
            let enabled = !self.locked() && editor.writable(cx);
            editor.view.update(cx, |view, cx| {
                view.editing = enabled;
                for control in view.custom.values() { control.set_editing(enabled, cx); }
                cx.notify();
            });
        }
    }

    fn begin_request(&mut self, command: Command, keys: Vec<u64>, after: Option<Intent>, window: &mut Window, cx: &mut Context<Self>) {
        self.busy = true; self.error = false; self.sync_editing(cx); cx.notify();
        let receiver = self.database.as_ref().map_err(Clone::clone).and_then(|db| db.send(command));
        match receiver {
            Err(error) => self.completed(Err(error), keys, after, window, cx),
            Ok(receiver) => self.task = Some(cx.spawn_in(window, async move |this, cx| {
                let result = receiver.recv().await.unwrap_or_else(|_| Err(DbError::new("worker", "The database worker stopped. Your edits are still here.")));
                let _ = this.update_in(cx, |this, window, cx| this.completed(result, keys, after, window, cx));
            })),
        }
    }

    fn completed(&mut self, result: DbResult, keys: Vec<u64>, after: Option<Intent>, window: &mut Window, cx: &mut Context<Self>) {
        self.busy = false;
        match result {
            Err(error) => {
                if self.loaded { window.push_notification(Notification::error(error.message.clone()), cx); }
                self.status = error.message; self.error = true; self.quit_requested = false;
            }
            Ok(records) => {
                if matches!(after, Some(Intent::Delete(_))) {
                    let deleted = records.first().expect("worker returns the deleted identity");
                    self.records.retain(|record| (record.model, record.id) != (deleted.model, deleted.id));
                    if self.selected_record == Some((deleted.model, deleted.id)) { self.selected_record = None; }
                }
                else if keys.is_empty() { self.records = records; self.loaded = true; self.records_ready = true; self.status.clear(); }
                else {
                    for (key, record) in keys.iter().zip(records) {
                        if let Some(editor) = self.editors.iter_mut().find(|e| e.key == *key) {
                            editor.view.update(cx, |view, cx| view.load_values(&record.values, window, cx));
                            editor.baseline = Some(record.clone());
                        }
                        self.records.retain(|old| old.model != record.model || old.id != record.id);
                        self.records.push(record);
                    }
                    self.records.sort_by_key(|record| record.title().to_lowercase());
                    self.status = "Saved.".into();
                    if after != Some(Intent::Quit) { window.push_notification(Notification::success("Saved successfully."), cx); }
                }
                for editor in &self.editors { editor.view.update(cx, |view, cx| view.update_choices(&self.records, window, cx)); }
                self.refresh_tables(cx);
                if let Some(intent) = after { self.finish_intent(intent, window, cx); }
                if self.quit_requested && !self.exit_ready {
                    self.quit_requested = false;
                    self.request_intent(Intent::Quit, window, cx);
                }
            }
        }
        self.sync_editing(cx); cx.notify();
    }
}
