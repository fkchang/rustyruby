use gpui_kit::component::dialog::DialogId;

const IMPORT_PREVIEW_ROWS: usize = 5;
const IMPORT_REVIEW_ISSUES: usize = 8;

struct ImportReview {
    model: &'static str,
    changes: Vec<Change>,
    issues: Vec<String>,
    issue_count: usize,
    row_count: usize,
}

impl ImportReview {
    fn new(model: &'static str) -> Self {
        Self { model, changes: Vec::new(), issues: Vec::new(), issue_count: 0, row_count: 0 }
    }

    fn issue(&mut self, message: String) {
        self.issue_count += 1;
        if self.issues.len() < IMPORT_REVIEW_ISSUES { self.issues.push(review_text(&message, 200)); }
    }

    fn valid(&self) -> bool { self.issue_count == 0 && !self.changes.is_empty() }

    fn validation_message(&self) -> String {
        let mut message = self.issues.join("\n");
        let remaining = self.issue_count - self.issues.len();
        if remaining > 0 { message.push_str(&format!("\n{remaining} additional issues.")); }
        message
    }

    fn preview(&self) -> ImportPreview {
        let definition = spec(self.model);
        let rows = self.changes.iter().take(IMPORT_PREVIEW_ROWS).map(|change| {
            definition.fields.iter().take(8).map(|field| {
                let value = match &change.values.0[field.key] {
                    Value::Text(text) => review_text(text, 80),
                    Value::Flag(flag) => flag.to_string(),
                };
                format!("{}: {}", field.label, if value.is_empty() { "\u{2013}" } else { &value })
            }).collect::<Vec<_>>().join(" \u{00b7} ")
        }).collect::<Vec<_>>();
        let summary = format!("{} CSV {}", self.row_count, if self.row_count == 1 { "record" } else { "records" });
        let preview_label = if self.changes.len() > rows.len() { format!("First {} parsed records", rows.len()) }
            else { "Parsed records".into() };
        let validation = (!self.valid()).then(|| DisplayValue {
            title: "Fix the CSV before importing".into(),
            text: self.validation_message(),
            tone: Tone::Danger,
        });
        ImportPreview { summary, preview_label, rows, validation }
    }
}

fn review_text(text: &str, limit: usize) -> String {
    let mut chars = text.chars();
    let mut output: String = chars.by_ref().take(limit).map(|c| if c.is_control() { ' ' } else { c }).collect();
    if chars.next().is_some() { output.push('\u{2026}'); }
    output
}

struct ImportPreview {
    summary: String,
    preview_label: String,
    rows: Vec<String>,
    validation: Option<DisplayValue>,
}

impl ImportPreview {
    fn render(&self, window: &mut Window, cx: &mut App) -> AnyElement {
        use gpui_kit::base::StyledExt;

        div().id("csv-preview").max_h(px(320.)).overflow_y_scroll().flex().flex_col().gap_2()
            .child(div().font_semibold().child(self.summary.clone()))
            .when_some(self.validation.as_ref(), |body, validation| body.child(
                render_display_component(FEEDBACK_COMPONENT, "csv-issues".into(), validation, window, cx)))
            .when(!self.rows.is_empty(), |body| body
                .child(div().text_sm().text_color(cx.theme().muted_foreground).child(self.preview_label.clone()))
                .children(self.rows.iter().map(|row| div().p_2().border_b_1().border_color(cx.theme().border).child(row.clone()))))
            .into_any_element()
    }
}

struct OpenImportReview {
    id: DialogId,
    result: ImportReview,
}

impl EditorApp {
    fn import_selected(&mut self, path: String, window: &mut Window, cx: &mut Context<Self>) {
        if self.locked() || !self.loaded { return; }
        let Some(import) = IMPORT_SPEC else { return; };
        if !import.review_dialog { self.start_import(path, window, cx); return; }

        self.preparing_review = true;
        let job = self.begin_import_activity("Preparing CSV review...", cx);
        let response = self.database.as_ref().map_err(Clone::clone).and_then(|db| db.review(import.model, path, job));
        match response {
            Err(error) => self.finish_import_review(import, Err(error), window, cx),
            Ok(response) => self.task = Some(cx.spawn_in(window, async move |this, cx| {
                let result = response.recv().await.unwrap_or_else(|_| Err(DbError::new("worker", "Database worker stopped during CSV review.")));
                let _ = this.update_in(cx, |app, window, cx| app.finish_import_review(import, result, window, cx));
            })),
        }
    }

    fn finish_import_review(&mut self, import: ImportSpec, result: Result<ImportReview, DbError>, window: &mut Window, cx: &mut Context<Self>) {
        self.preparing_review = false;
        let cancelled = self.end_import_activity();
        self.activity = Activity::default();
        let quitting = std::mem::take(&mut self.quit_requested);
        if cancelled || quitting || result.as_ref().is_err_and(|err| err.kind == "cancelled") {
            self.status = "Import cancelled.".into();
        } else {
            match result {
                Ok(review) => self.open_import_review(import, review, window, cx),
                Err(error) if error.kind == "csv" => {
                    let mut review = ImportReview::new(import.model);
                    review.issue(error.message);
                    self.open_import_review(import, review, window, cx);
                }
                Err(error) => {
                    self.error = true;
                    self.status = error.message;
                    window.push_notification(Notification::error(self.status.clone()), cx);
                }
            }
        }
        self.sync_editing(cx);
        if quitting { self.request_intent(Intent::Quit, window, cx); }
        cx.notify();
    }

    fn open_import_review(&mut self, import: ImportSpec, review: ImportReview, window: &mut Window, cx: &mut Context<Self>) {
        let preview = review.preview();
        let dialog_id = std::rc::Rc::new(std::cell::Cell::new(None));
        let action = |handler: fn(&mut Self, DialogId, &mut Window, &mut Context<Self>)| -> DialogAction {
            let app = cx.weak_entity();
            let dialog_id = dialog_id.clone();
            std::rc::Rc::new(move |window, cx| {
                let app = app.clone();
                let dialog_id = dialog_id.clone();
                window.defer(cx, move |window, cx| {
                    if let Some(id) = dialog_id.get() {
                        let _ = app.update(cx, |app, cx| handler(app, id, window, cx));
                    }
                });
            })
        };
        let request = DialogRequest {
            title: format!("Review {} import", spec(review.model).singular.to_lowercase()),
            confirm_label: "Import".into(),
            can_confirm: review.valid(),
            body: std::rc::Rc::new(move |window, cx| preview.render(window, cx)),
            on_confirm: action(Self::confirm_import_review),
            on_cancel: action(Self::cancel_import_review),
        };
        let id = open_dialog_component(import.dialog, request, window, cx);
        dialog_id.set(Some(id));
        self.status.clear();
        self.review = Some(OpenImportReview { id, result: review });
    }

    fn confirm_import_review(&mut self, id: DialogId, window: &mut Window, cx: &mut Context<Self>) {
        if !self.review.as_ref().is_some_and(|review| review.id == id && review.result.valid()) { return; }
        let changes = self.review.take().unwrap().result.changes;
        let job = self.begin_import_activity("Importing new records...", cx);
        let response = self.database.as_ref().map_err(Clone::clone).and_then(|db| db.send(Command::ImportSnapshot { changes, job }));
        self.await_import(response, window, cx);
    }

    fn cancel_import_review(&mut self, id: DialogId, _: &mut Window, cx: &mut Context<Self>) {
        if !self.review.as_ref().is_some_and(|review| review.id == id) { return; }
        self.review = None;
        self.status = "Import cancelled.".into();
        self.sync_editing(cx);
        cx.notify();
    }

    fn dismiss_import_review(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        if let Some(review) = self.review.as_ref() {
            let id = review.id;
            self.cancel_import_review(id, window, cx);
            window.close_dialog_by_id(id, cx);
        }
    }
}
