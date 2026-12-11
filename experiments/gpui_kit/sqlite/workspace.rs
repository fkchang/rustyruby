struct ProfileForm {
    children: Vec<Entity<FormView>>,
    baseline: Vec<FormRecord>,
    active: usize,
    busy: bool,
    status: String,
    error: Option<DbFailure>,
    database: Result<DbClient, DbFailure>,
    task: Option<Task<()>>,
    _subscriptions: Vec<Subscription>,
}

impl ProfileForm {
    fn new(path: String, window: &mut Window, cx: &mut Context<Self>) -> Self {
        let mut subscriptions = Vec::new();
        let children = RECORD_IDS.iter().map(|_| {
            let child = cx.new(|cx| FormView::new(window, cx));
            child.update(cx, |child, _| child.editing = false);
            subscriptions.push(cx.observe(&child, |_, _, cx| cx.notify()));
            child
        }).collect();
        let mut form = Self { children, baseline: Vec::new(), active: 0, busy: false,
            status: "Loading profiles...".into(), error: None, database: DbClient::start(path),
            task: None, _subscriptions: subscriptions };
        form.request(DbCommand::Load(RECORD_IDS.to_vec()), window, cx);
        form
    }

    fn values(&self, cx: &App) -> Vec<FormRecord> {
        self.children.iter().zip(RECORD_IDS).map(|(child, id)| FormRecord {
            id: *id, values: child.read(cx).values(),
        }).collect()
    }

    fn dirty(&self, cx: &App) -> bool { !self.baseline.is_empty() && self.values(cx) != self.baseline }

    fn submit(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        if self.busy || !self.dirty(cx) { return; }
        let values = self.values(cx);
        let drafts = SAVE_ORDER.iter().map(|index| values[*index].clone()).collect();
        self.status = "Saving both profiles...".into();
        self.request(DbCommand::Save(drafts), window, cx);
    }

    fn set_busy(&mut self, busy: bool, cx: &mut Context<Self>) {
        self.busy = busy;
        for child in &self.children {
            child.update(cx, |child, cx| { child.editing = !busy && !self.baseline.is_empty(); cx.notify(); });
        }
        cx.notify();
    }

    fn request(&mut self, command: DbCommand, window: &mut Window, cx: &mut Context<Self>) {
        let loading = matches!(command, DbCommand::Load(_));
        self.error = None;
        self.set_busy(true, cx);
        let receiver = self.database.as_ref().map_err(Clone::clone).and_then(|db| db.request(command));
        match receiver {
            Err(error) => self.complete(Err(error), loading, window, cx),
            Ok(receiver) => {
                self.task = Some(cx.spawn_in(window, async move |this, cx| {
                    let result = receiver.recv().await.unwrap_or_else(|_| Err(DbFailure::unavailable("Database worker stopped before replying")));
                    let _ = this.update_in(cx, |this, window, cx| this.complete(result, loading, window, cx));
                }));
            }
        }
    }

    fn complete(&mut self, result: DbResult, loading: bool, window: &mut Window, cx: &mut Context<Self>) {
        match result {
            Ok(records) => {
                // Only a committed response may replace drafts and establish a clean baseline.
                self.baseline = RECORD_IDS.iter().map(|id| records.iter().find(|row| row.id == *id).expect("worker returned every requested record").clone()).collect();
                for (child, row) in self.children.iter().zip(&self.baseline) {
                    child.update(cx, |child, cx| child.load_values(&row.values, window, cx));
                }
                self.status = if loading { "Profiles loaded. Changes stay local until Submit." } else { "Both profiles saved." }.into();
            }
            Err(error) => {
                self.status = if error.rolled_back { "Save failed. All database changes were rolled back; your edits are still here." }
                    else if loading { "Could not load profiles." }
                    else { "Save was not confirmed. Your edits are still here; check the database before retrying." }.into();
                self.error = Some(error);
            }
        }
        self.set_busy(false, cx);
    }
}

impl Render for ProfileForm {
    fn render(&mut self, _window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let status = if !self.busy && self.error.is_none() && self.dirty(cx) { "Unsaved changes".into() } else { self.status.clone() };
        let error = self.error.as_ref().map(|error| format!("{}{}: {}", error.kind,
            error.record_id.map(|id| format!(" (record {id})")).unwrap_or_default(), error.message)).unwrap_or_default();
        div().size_full().flex().flex_col().gap_4().p_6().bg(cx.theme().background).text_color(cx.theme().foreground)
            .child(TabBar::new("tabs").selected_index(self.active)
                .children(TAB_LABELS.iter().map(|label| Tab::new().label(*label)))
                .on_click(cx.listener(|this, index, _, cx| { this.active = *index; cx.notify(); })))
            .child(self.children[self.active].clone())
            .child(div().id("form-status").child(status))
            .child(div().id("form-error").child(error))
            .child(Button::new("submit").label(SUBMIT_LABEL).disabled(self.busy || !self.dirty(cx))
                .on_click(cx.listener(|this, _, window, cx| this.submit(window, cx))))
    }
}
