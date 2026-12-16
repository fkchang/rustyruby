#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Intent { Close(u64), Delete(u64), Quit }

impl EditorApp {
    fn close_active(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        if let Some(key) = self.active { self.request_intent(Intent::Close(key), window, cx); }
    }
    fn intent_keys(&self, intent: Intent) -> Vec<u64> {
        self.editors.iter().filter(|editor| match intent {
            Intent::Quit => true, Intent::Close(key) => editor.key == key, Intent::Delete(_) => false,
        }).map(|e| e.key).collect()
    }

    fn request_intent(&mut self, intent: Intent, window: &mut Window, cx: &mut Context<Self>) {
        if self.pending.is_some() || self.exit_ready { return; }
        if intent == Intent::Quit {
            if let Some(dialog) = self.palette_dialog.take() { window.close_dialog_by_id(dialog, cx); }
        }
        if self.busy {
            if intent == Intent::Quit {
                self.quit_requested = true;
                if self.preparing_review {
                    self.cancel_import(window, cx);
                } else {
                    self.status = "Finishing the database operation before quitting...".into();
                }
                cx.notify();
            }
            return;
        }
        if self.review.is_some() {
            if intent != Intent::Quit { return; }
            self.dismiss_import_review(window, cx);
        }
        let keys = self.intent_keys(intent);
        let dirty: Vec<_> = self.editors.iter().filter(|e| keys.contains(&e.key) && e.dirty(cx)).collect();
        if dirty.is_empty() { self.finish_intent(intent, window, cx); return; }
        let detail = dirty.iter().map(|editor| editor.title(cx)).collect::<Vec<_>>().join("\n");
        let title = if intent == Intent::Quit { "Save changes before quitting?" } else { "Save changes before closing this tab?" };
        self.confirm_intent(intent, title, Some(&detail),
            &[PromptButton::ok("Save"), PromptButton::new("Discard"), PromptButton::cancel("Cancel")], window, cx);
    }

    fn request_delete(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        if !self.can_run_action("delete_record", cx) { return; }
        let Some(editor) = self.active_editor() else { return; };
        let Some(record) = editor.baseline.as_ref() else { return; };
        let intent = Intent::Delete(editor.key);
        self.confirm_intent(intent, &format!("Delete {} (ID {})?", record.title(), record.id), None,
            &[PromptButton::cancel("Cancel"), PromptButton::new("Delete")], window, cx);
    }

    fn delete_editor(&mut self, key: u64, window: &mut Window, cx: &mut Context<Self>) {
        let Some(editor) = self.editors.iter().find(|editor| editor.key == key) else { return; };
        if editor.dirty(cx) || !spec(editor.model(cx)).crud.delete { return; }
        let Some(record) = editor.baseline.clone() else { return; };
        self.status = "Deleting...".into();
        self.begin_request(Command::Delete(record), Vec::new(), Some(Intent::Delete(key)), window, cx);
    }

    fn confirm_intent(&mut self, intent: Intent, title: &str, detail: Option<&str>, buttons: &[PromptButton],
        window: &mut Window, cx: &mut Context<Self>) {
        self.pending = Some(intent); self.sync_editing(cx); cx.notify();
        let answer = window.prompt(PromptLevel::Warning, title, detail, buttons, cx);
        self.prompt_task = Some(cx.spawn_in(window, async move |this, cx| {
            let choice = answer.await.unwrap_or(2);
            let _ = this.update_in(cx, |app, window, cx| app.resolve_prompt(choice, window, cx));
        }));
    }

    fn resolve_prompt(&mut self, choice: usize, window: &mut Window, cx: &mut Context<Self>) {
        let Some(intent) = self.pending.take() else { return; };
        match (intent, choice) {
            (Intent::Delete(key), 1) => self.delete_editor(key, window, cx),
            (Intent::Delete(_), _) => { self.status = "Continue editing.".into(); self.error = false; }
            (_, 0) => self.save_keys(self.intent_keys(intent), Some(intent), window, cx),
            (_, 1) => self.finish_intent(intent, window, cx),
            _ => { self.status = "Continue editing.".into(); self.error = false; }
        }
        self.sync_editing(cx); cx.notify();
    }

    fn finish_intent(&mut self, intent: Intent, window: &mut Window, cx: &mut Context<Self>) {
        match intent {
            Intent::Quit => { self.exit_ready = true; cx.quit(); }
            Intent::Close(key) | Intent::Delete(key) => {
                if let Some(index) = self.editors.iter().position(|e| e.key == key) {
                    self.editors.remove(index);
                    if self.active == Some(key) {
                        self.active = self.editors.get(index).or_else(|| self.editors.last()).map(|editor| editor.key);
                        self.focus_selected_table_record(window, cx);
                    }
                    self.status = if matches!(intent, Intent::Delete(_)) { "Deleted.".into() } else { String::new() };
                    self.error = false;
                }
            }
        }
        cx.notify();
    }
}
