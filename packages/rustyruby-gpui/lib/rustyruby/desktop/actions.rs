#[derive(Clone, Copy, PartialEq, Eq)]
enum ActionHandler { NewRecord(Option<&'static str>), Save, Revert, OpenSelected, DeleteRecord, CloseTab, ImportCsv, Quit, ClearSearch }

#[derive(Clone, Copy)]
enum ActionPredicate { Ready, Dirty, Selected, Editor }

struct ActionSpec {
    id: &'static str,
    label: &'static str,
    shortcut: Option<&'static str>,
    handler: ActionHandler,
    predicate: Option<ActionPredicate>,
}

struct ActionMenuSpec { label: &'static str, component: &'static str, actions: &'static [&'static str] }
struct ContextMenuSpec { model: &'static str, component: &'static str, actions: &'static [&'static str] }
struct PaletteSpec { shortcut: &'static str, component: &'static str }
type RecordTarget = (&'static str, i64);

#[derive(Clone, PartialEq, Action)]
#[action(namespace = editors, no_json)]
struct RunDesktopAction(&'static str);

const OPEN_PALETTE_ACTION: &str = "__command_palette";

fn action_spec(id: &str) -> Option<&'static ActionSpec> { DESKTOP_ACTIONS.iter().find(|action| action.id == id) }

fn desktop_binding(shortcut: &str, id: &'static str, cx: &App) -> KeyBinding {
    if id == "open_selected" { return KeyBinding::new("enter", RunDesktopAction(id), Some("RecordBrowser")); }
    let key = native_shortcut(shortcut);
    KeyBinding::load(&key, Box::new(RunDesktopAction(id)), None, false, None, cx)
        .expect("compiler-checked desktop shortcut")
}

fn configure_editor(cx: &mut App) {
    let mut keys: Vec<_> = DESKTOP_ACTIONS.iter().filter_map(|action| action.shortcut.map(|key| desktop_binding(key, action.id, cx))).collect();
    if let Some(ref palette) = PALETTE_SPEC {
        keys.push(desktop_binding(palette.shortcut, OPEN_PALETTE_ACTION, cx));
    }
    cx.bind_keys(keys);
    let table_sort_keys = ["alt-1", "alt-2", "alt-3", "alt-4", "alt-5", "alt-6", "alt-7", "alt-8", "alt-9"];
    cx.bind_keys(table_sort_keys.into_iter().enumerate().map(|(column, key)|
        KeyBinding::new(key, SortRecordColumn(column), Some("EditableRecordTable"))));
    if !VIRTUAL_LISTS.is_empty() {
        cx.bind_keys([
            KeyBinding::new("up", PreviousVirtualRecord, Some("VirtualRecordList")),
            KeyBinding::new("down", NextVirtualRecord, Some("VirtualRecordList")),
        ]);
    }
    let mut file: Vec<_> = ["new_record", "save", "close_tab", "import_csv"].into_iter().filter_map(action_spec)
        .map(|action| MenuItem::action(action.label, RunDesktopAction(action.id))).collect();
    if PALETTE_SPEC.is_some() { file.push(MenuItem::action("Command Palette...", RunDesktopAction(OPEN_PALETTE_ACTION))); }
    cx.set_menus([
        Menu::new(APP_TITLE).items([MenuItem::action("Quit", RunDesktopAction("quit"))]),
        Menu::new("File").items(file),
        text_keymap::edit_menu(),
    ]);
}

fn route_desktop_actions(app: WeakEntity<EditorApp>, window: AnyWindowHandle, cx: &mut App) {
    cx.on_action(move |action: &RunDesktopAction, cx| {
        let id = action.0;
        let app = app.clone();
        cx.defer(move |cx| {
            let _ = window.update(cx, |_, window, cx| app.update(cx, |app, cx| app.dispatch_action(id, None, window, cx)));
        });
    });
}

fn action_items(app: WeakEntity<EditorApp>, ids: Option<&'static [&'static str]>, row: Option<RecordTarget>) -> ActionItems {
    std::rc::Rc::new(move |cx| {
        let Some(entity) = app.upgrade() else { return Vec::new(); };
        let state = entity.read(cx);
        let item = |action: &'static ActionSpec| {
            let app = app.clone();
            let id = action.id;
            ActionItem { id, label: action.label, shortcut: action.shortcut, enabled: state.action_available(action, row, cx),
                run: std::rc::Rc::new(move |window, cx| {
                    let app = app.clone();
                    window.defer(cx, move |window, cx| {
                        let _ = app.update(cx, |state, cx| state.dispatch_action(id, row, window, cx));
                    });
                }),
            }
        };
        match ids {
            Some(ids) => ids.iter().filter_map(|id| action_spec(id)).map(item).collect(),
            None => DESKTOP_ACTIONS.iter().map(item).collect(),
        }
    })
}

impl EditorApp {
    fn action_target(&self, row: Option<RecordTarget>, cx: &App) -> Option<RecordTarget> {
        let target = row.or(self.selected_record)?;
        if target.0 != EDITORS[self.selected_model].model { return None; }
        let record = self.records.iter().find(|record| record.model == target.0 && record.id == target.1)?;
        let query = self.search.read(cx).value().trim().to_lowercase();
        self.record_matches_filters(record, &query).then_some(target)
    }

    fn can_run_action(&self, id: &str, cx: &App) -> bool {
        action_spec(id).is_some_and(|action| self.action_available(action, None, cx))
    }

    fn action_available(&self, action: &ActionSpec, row: Option<RecordTarget>, cx: &App) -> bool {
        if row.is_some() && action.handler != ActionHandler::OpenSelected { return false; }
        if action.handler == ActionHandler::Quit { return !self.exit_ready && self.pending.is_none(); }
        if self.locked() || !self.loaded || self.exit_ready { return false; }

        let has_editor = self.active_editor().is_some();
        let dirty = || self.active_editor().is_some_and(|editor| editor.dirty(cx));
        let selected = || self.action_target(row, cx).is_some();
        let permitted = match action.handler {
            ActionHandler::NewRecord(model) => spec(model.unwrap_or(EDITORS[self.selected_model].model)).crud.create,
            ActionHandler::Save | ActionHandler::Revert => dirty() && self.active_editor().is_some_and(|editor| editor.writable(cx)),
            ActionHandler::DeleteRecord => self.active_editor().is_some_and(|editor|
                editor.baseline.is_some() && !editor.dirty(cx) && spec(editor.model(cx)).crud.delete),
            ActionHandler::OpenSelected => selected(),
            ActionHandler::CloseTab => has_editor,
            ActionHandler::ClearSearch => !self.search.read(cx).value().is_empty(),
            _ => true,
        };
        permitted && match action.predicate {
            Some(ActionPredicate::Dirty) => dirty(),
            Some(ActionPredicate::Selected) => selected(),
            Some(ActionPredicate::Editor) => has_editor,
            Some(ActionPredicate::Ready) | None => true,
        }
    }

    fn dispatch_action(&mut self, id: &str, row: Option<RecordTarget>, window: &mut Window, cx: &mut Context<Self>) {
        if id == OPEN_PALETTE_ACTION {
            self.show_action_palette(window, cx);
            return;
        }
        let Some(action) = action_spec(id) else { return; };
        if !self.action_available(action, row, cx) { return; }
        if action.handler != ActionHandler::Quit && window.has_active_dialog(cx) { return; }
        match action.handler {
            ActionHandler::NewRecord(Some(model)) => self.add_editor(model, None, window, cx),
            ActionHandler::NewRecord(None) => self.new_record(window, cx),
            ActionHandler::Save => self.save_active(window, cx),
            ActionHandler::Revert => self.revert_active(window, cx),
            ActionHandler::DeleteRecord => self.request_delete(window, cx),
            ActionHandler::OpenSelected => {
                if let Some((model, id)) = self.action_target(row, cx) { self.open_record(model, id, window, cx); }
            }
            ActionHandler::CloseTab => self.close_active(window, cx),
            ActionHandler::ImportCsv => self.choose_import(window, cx),
            ActionHandler::Quit => self.request_intent(Intent::Quit, window, cx),
            ActionHandler::ClearSearch => self.clear_search(window, cx),
        }
    }

    fn show_action_palette(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        let Some(ref palette) = PALETTE_SPEC else { return; };
        if self.locked() || !self.loaded || self.exit_ready || window.has_active_dialog(cx) { return; }
        let app = cx.weak_entity();
        let request = PaletteRequest {
            items: action_items(app.clone(), None, None),
            on_close: std::rc::Rc::new(move |id, window, cx| {
                let app = app.clone();
                window.defer(cx, move |_, cx| {
                    let _ = app.update(cx, |app, _| {
                        if app.palette_dialog == Some(id) { app.palette_dialog = None; }
                    });
                });
            }),
        };
        self.palette_dialog = Some(open_palette_component(palette.component, request, window, cx));
    }
}
