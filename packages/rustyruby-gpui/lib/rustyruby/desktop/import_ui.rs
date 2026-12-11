#[derive(Clone, Copy)]
struct ImportSpec { model: &'static str, progress: &'static str, spinner: &'static str, review_dialog: bool, dialog: &'static str }

#[derive(Clone)]
struct ImportJob {
    cancelled: std::sync::Arc<std::sync::atomic::AtomicBool>,
    progress: async_channel::Sender<Activity>,
}
impl ImportJob {
    fn check(&self) -> Result<(), DbError> {
        if self.cancelled.load(std::sync::atomic::Ordering::SeqCst) { Err(DbError::new("cancelled", "Import cancelled.")) } else { Ok(()) }
    }
    fn report(&self, current: usize, total: usize, label: String) {
        let _ = self.progress.send_blocking(Activity { running: true, current, total, label });
    }
}

impl EditorApp {
    fn choose_import(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        if self.locked() || !self.loaded || IMPORT_SPEC.is_none() { return; }
        self.picking_file = true; self.sync_editing(cx); cx.notify();
        let paths = cx.prompt_for_paths(PathPromptOptions { files: true, directories: false, multiple: false, prompt: Some("Import CSV".into()) });
        self.import_picker = Some(cx.spawn_in(window, async move |this, cx| {
            let result = paths.await;
            let _ = this.update_in(cx, |app, window, cx| {
                app.picking_file = false;
                match result {
                    Ok(Ok(Some(paths))) if paths.len() == 1 => {
                        if let Some(path) = paths[0].to_str() { app.import_selected(path.into(), window, cx); }
                        else { app.status = "CSV path must be UTF-8.".into(); app.error = true; }
                    }
                    Ok(Ok(_)) => {},
                    _ => { app.status = "Could not open the CSV file picker.".into(); app.error = true; }
                }
                app.sync_editing(cx); cx.notify();
            });
        }));
    }

    fn start_import(&mut self, path: String, window: &mut Window, cx: &mut Context<Self>) {
        if self.locked() || !self.loaded { return; }
        let Some(import) = IMPORT_SPEC else { return; };
        let job = self.begin_import_activity("Importing new records...", cx);
        let response = self.database.as_ref().map_err(Clone::clone).and_then(|db| db.send(Command::Import { model: import.model, path, job }));
        self.await_import(response, window, cx);
    }

    fn begin_import_activity(&mut self, status: &str, cx: &mut Context<Self>) -> ImportJob {
        let cancelled = std::sync::Arc::new(std::sync::atomic::AtomicBool::new(false));
        let (progress, updates) = async_channel::bounded(8);
        let job = ImportJob { cancelled: cancelled.clone(), progress };
        self.import_cancel = Some(cancelled);
        self.activity = Activity { running: true, label: status.into(), ..Default::default() };
        self.busy = true; self.error = false; self.status = status.into();
        self.sync_editing(cx); cx.notify();
        self.progress_task = Some(cx.spawn(async move |this, cx| {
            while let Ok(activity) = updates.recv().await {
                let _ = this.update(cx, |app, cx| {
                    app.activity = activity;
                    if app.import_cancel.as_ref().is_some_and(|flag| flag.load(std::sync::atomic::Ordering::SeqCst)) {
                        app.activity.label = "Cancelling import...".into();
                    }
                    cx.notify();
                });
            }
        }));
        job
    }

    fn await_import(&mut self, response: Result<async_channel::Receiver<DbResult>, DbError>, window: &mut Window, cx: &mut Context<Self>) {
        match response {
            Err(error) => self.finish_import(Err(error), window, cx),
            Ok(response) => self.task = Some(cx.spawn_in(window, async move |this, cx| {
                let result = response.recv().await.unwrap_or_else(|_| Err(DbError::new("worker", "Database worker stopped during import.")));
                let _ = this.update_in(cx, |app, window, cx| app.finish_import(result, window, cx));
            })),
        }
    }

    fn cancel_import(&mut self, _: &mut Window, cx: &mut Context<Self>) {
        if let Some(cancelled) = &self.import_cancel {
            cancelled.store(true, std::sync::atomic::Ordering::SeqCst);
            self.activity.label = "Cancelling import...".into(); cx.notify();
        }
    }

    fn end_import_activity(&mut self) -> bool {
        let cancellation_requested = self.import_cancel.take().is_some_and(|flag| flag.load(std::sync::atomic::Ordering::SeqCst));
        self.progress_task = None; self.busy = false; self.activity.running = false;
        cancellation_requested
    }

    fn finish_import(&mut self, result: DbResult, window: &mut Window, cx: &mut Context<Self>) {
        let cancellation_requested = self.end_import_activity();
        let successful_or_cancelled = match result {
            Ok(records) => {
                let count = records.len();
                self.records.extend(records); self.records.sort_by_key(|record| record.title().to_lowercase());
                self.activity.current = count; self.activity.total = count;
                self.status = format!("Imported {count} records.{}", if cancellation_requested { " Import completed before cancellation took effect." } else { "" });
                self.activity.label = self.status.clone(); self.error = false;
                window.push_notification(Notification::success(self.status.clone()), cx);
                true
            }
            Err(error) => {
                self.error = error.kind != "cancelled"; self.status = error.message;
                self.activity = Activity::default();
                if self.error { window.push_notification(Notification::error(self.status.clone()), cx); }
                !self.error
            }
        };
        for editor in &self.editors { editor.view.update(cx, |view, cx| view.update_choices(&self.records, window, cx)); }
        self.refresh_tables(cx); self.sync_editing(cx);
        if self.quit_requested && successful_or_cancelled {
            self.quit_requested = false; self.request_intent(Intent::Quit, window, cx);
        } else { self.quit_requested = false; }
        cx.notify();
    }
}
