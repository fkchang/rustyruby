#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Intent { Close(u64), Quit }
gpui_kit::actions!(editors, [NewRecord, SaveRecord, CloseEditor, QuitEditor, OpenSelected, ImportCsv]);

fn configure_editor(cx: &mut App) {
    let keys = if cfg!(target_os = "macos") { ["cmd-n", "cmd-s", "cmd-w", "cmd-q"] }
        else { ["ctrl-n", "ctrl-s", "ctrl-w", "ctrl-q"] };
    cx.bind_keys([
        KeyBinding::new(keys[0], NewRecord, None),
        KeyBinding::new(keys[1], SaveRecord, None),
        KeyBinding::new(keys[2], CloseEditor, None),
        KeyBinding::new(keys[3], QuitEditor, None),
        KeyBinding::new("enter", OpenSelected, Some("RecordBrowser")),
    ]);
    let mut file_menu = vec![MenuItem::action("New Record", NewRecord), MenuItem::action("Save", SaveRecord), MenuItem::action("Close Tab", CloseEditor)];
    if IMPORT_SPEC.is_some() {
        cx.bind_keys([KeyBinding::new(if cfg!(target_os = "macos") { "cmd-i" } else { "ctrl-i" }, ImportCsv, None)]);
        file_menu.push(MenuItem::action("Import CSV...", ImportCsv));
    }
    cx.set_menus([
        Menu::new(APP_TITLE).items([MenuItem::action("Quit", QuitEditor)]),
        Menu::new("File").items(file_menu),
    ]);
}

fn route_action<A: Action>(entity: WeakEntity<EditorApp>, window: AnyWindowHandle,
    handler: fn(&mut EditorApp, &mut Window, &mut Context<EditorApp>), cx: &mut App) {
    cx.on_action(move |_: &A, cx| {
        let entity = entity.clone();
        cx.defer(move |cx| {
            let _ = window.update(cx, |_, window, cx| entity.update(cx, |app, cx| handler(app, window, cx)));
        });
    });
}

impl EditorApp {
    fn quit(&mut self, window: &mut Window, cx: &mut Context<Self>) { self.request_intent(Intent::Quit, window, cx); }
    fn close_active(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        if let Some(key) = self.active { self.request_intent(Intent::Close(key), window, cx); }
    }
    fn intent_keys(&self, intent: Intent) -> Vec<u64> {
        self.editors.iter().filter(|editor| match intent { Intent::Quit => true, Intent::Close(key) => editor.key == key }).map(|e| e.key).collect()
    }

    fn request_intent(&mut self, intent: Intent, window: &mut Window, cx: &mut Context<Self>) {
        if self.pending.is_some() || self.exit_ready { return; }
        if self.busy {
            if intent == Intent::Quit { self.quit_requested = true; self.status = "Finishing the database operation before quitting...".into(); cx.notify(); }
            return;
        }
        let keys = self.intent_keys(intent);
        let dirty: Vec<_> = self.editors.iter().filter(|e| keys.contains(&e.key) && e.dirty(cx)).collect();
        if dirty.is_empty() { self.finish_intent(intent, cx); return; }
        let detail = dirty.iter().map(|editor| editor.title(cx)).collect::<Vec<_>>().join("\n");
        let title = if intent == Intent::Quit { "Save changes before quitting?" } else { "Save changes before closing this tab?" };
        self.pending = Some(intent); self.sync_editing(cx); cx.notify();
        let answer = window.prompt(PromptLevel::Warning, title, Some(&detail),
            &[PromptButton::ok("Save"), PromptButton::new("Discard"), PromptButton::cancel("Cancel")], cx);
        self.prompt_task = Some(cx.spawn_in(window, async move |this, cx| {
            let choice = answer.await.unwrap_or(2);
            let _ = this.update_in(cx, |app, window, cx| app.resolve_prompt(choice, window, cx));
        }));
    }

    fn resolve_prompt(&mut self, choice: usize, window: &mut Window, cx: &mut Context<Self>) {
        let Some(intent) = self.pending.take() else { return; };
        match choice {
            0 => self.save_keys(self.intent_keys(intent), Some(intent), window, cx),
            1 => self.finish_intent(intent, cx),
            _ => { self.status = "Continue editing.".into(); self.error = false; }
        }
        self.sync_editing(cx); cx.notify();
    }

    fn finish_intent(&mut self, intent: Intent, cx: &mut Context<Self>) {
        match intent {
            Intent::Quit => { self.exit_ready = true; cx.quit(); }
            Intent::Close(key) => {
                if let Some(index) = self.editors.iter().position(|e| e.key == key) {
                    self.editors.remove(index);
                    if self.active == Some(key) {
                        self.active = self.editors.get(index).or_else(|| self.editors.last()).map(|editor| editor.key);
                    }
                    self.status.clear(); self.error = false;
                }
            }
        }
        cx.notify();
    }
}
