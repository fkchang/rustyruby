extern crate gpui_kit as gpui;

use browser::{Browser, Choice, Intent, RustPreview};
use gpui_kit::component::{
    alert::Alert,
    button::{Button, ButtonVariants},
    input::{
        Editor, EditorState, InputEvent, Position, RangeDecoration, RangeDecorationCollection,
        RangeDecorationStyle, RopeExt, Textarea, TextareaState,
    },
    label::Label,
    ActiveTheme, Disableable, Selectable, Sizable,
};
use gpui_kit::prelude::FluentBuilder;
use gpui_kit::*;
use process::Launch;
use protocol::{Action, RustOutput};
use std::{path::PathBuf, time::Duration};

const POLL_INTERVAL: Duration = Duration::from_millis(35);
actions!(learn_gpui, [RunExample, SaveDraft, QuitBrowser]);

#[derive(Clone, Copy, PartialEq, Eq)]
enum CodePane {
    Ruby,
    Rust,
}

struct LearnWindow {
    browser: Browser,
    source: Entity<EditorState>,
    _keymap: Subscription,
    output: Entity<TextareaState>,
    rust: Entity<EditorState>,
    editor_epoch: u64,
    poller: Option<Task<()>>,
    prompt_task: Option<Task<()>>,
    _editor_events: [Subscription; 4],
    ruby_highlights: RangeDecorationCollection,
    rust_highlights: RangeDecorationCollection,
    linked_cursor: Option<(CodePane, usize)>,
    hint_revealed: bool,
}

impl LearnWindow {
    fn new(launch: Launch, window: &mut Window, cx: &mut Context<Self>) -> Self {
        Self::with_mode(launch, false, window, cx)
    }

    fn with_mode(
        launch: Launch,
        university: bool,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) -> Self {
        let source = cx.new(|cx| EditorState::new(window, cx).language("ruby"));
        let output = cx.new(|cx| TextareaState::new(window, cx));
        let rust = cx.new(|cx| {
            let mut state = EditorState::new(window, cx).language("rust");
            state.set_readonly(true, cx);
            state
        });
        let ruby_events = cx.subscribe_in(
            &source,
            window,
            |view, source, event: &InputEvent, window, cx| match event {
                InputEvent::Change => {
                    view.browser.edit(source.read(cx).value().to_string());
                    view.clear_stale_highlights(cx);
                    cx.notify();
                }
                InputEvent::Focus => view.link_caret(CodePane::Ruby, window, cx),
                _ => {}
            },
        );
        let rust_focus =
            cx.subscribe_in(&rust, window, |view, _, event: &InputEvent, window, cx| {
                if matches!(event, InputEvent::Focus) {
                    view.link_caret(CodePane::Rust, window, cx);
                }
            });
        // GPUI sends state notifications for caret movement and mouse selection.
        let ruby_cursor = cx.observe_in(&source, window, |view, _, window, cx| {
            view.link_caret(CodePane::Ruby, window, cx);
        });
        let rust_cursor = cx.observe_in(&rust, window, |view, _, window, cx| {
            view.link_caret(CodePane::Rust, window, cx);
        });
        let ruby_highlights = source.update(cx, |state, cx| {
            state.create_range_decorations_collection(Vec::new(), cx)
        });
        let rust_highlights = rust.update(cx, |state, cx| {
            state.create_range_decorations_collection(Vec::new(), cx)
        });
        let weak = cx.weak_entity();
        window.on_window_should_close(cx, move |window, cx| {
            let _ = weak.update(cx, |view, cx| view.request(Intent::Quit, window, cx));
            false
        });
        let handle = window.window_handle();
        bind_action(cx, handle, LearnWindow::run, RunExample);
        bind_action(cx, handle, LearnWindow::save, SaveDraft);
        bind_action(
            cx,
            handle,
            |view, window, cx| view.request(Intent::Quit, window, cx),
            QuitBrowser,
        );

        let mut view = Self {
            browser: Browser::with_mode(launch, university),
            _keymap: text_keymap::TextKeymap::new(
                std::env::var("RUSTYRB_LEARN_KEYMAP").as_deref() == Ok("emacs"),
            )
            .install(source.clone().into(), cx),
            source,
            output,
            rust,
            editor_epoch: 0,
            poller: None,
            prompt_task: None,
            _editor_events: [ruby_events, rust_focus, ruby_cursor, rust_cursor],
            ruby_highlights,
            rust_highlights,
            linked_cursor: None,
            hint_revealed: false,
        };
        view.browser.catalog();
        view.refresh(window, cx);
        view
    }

    fn capture_draft(&mut self, cx: &App) {
        if self.browser.can_edit() {
            self.browser.edit(self.source.read(cx).value().to_string());
        }
    }

    fn run(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        self.capture_draft(cx);
        self.browser.run();
        self.refresh(window, cx);
    }

    fn save(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        self.capture_draft(cx);
        self.browser.save();
        self.refresh(window, cx);
    }

    fn preview_rust(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        self.capture_draft(cx);
        self.browser.preview_rust();
        self.refresh(window, cx);
    }

    fn request(&mut self, intent: Intent, window: &mut Window, cx: &mut Context<Self>) {
        self.capture_draft(cx);
        self.browser.request(intent);
        self.refresh(window, cx);
    }

    fn update_controls(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        self.clear_stale_highlights(cx);
        let readonly = !self.browser.can_edit();
        self.source.update(cx, |state, cx| {
            if self.editor_epoch != self.browser.document_epoch {
                let draft = self
                    .browser
                    .document
                    .as_ref()
                    .expect("loaded document")
                    .draft
                    .clone();
                state.set_value(draft, window, cx);
                self.editor_epoch = self.browser.document_epoch;
            }
            state.set_readonly(readonly, cx);
        });
        if self.output.read(cx).value().as_ref() != self.browser.output {
            self.output.update(cx, |state, cx| {
                state.set_value(self.browser.output.clone(), window, cx)
            });
        }
        let preview = match &self.browser.rust_preview {
            Some(RustPreview::Ready { output, .. }) => output.text(),
            _ => "",
        };
        if self.rust.read(cx).value().as_ref() != preview {
            self.rust.update(cx, |state, cx| {
                state.set_value(preview.to_owned(), window, cx);
                if matches!(
                    self.browser.rust_preview,
                    Some(RustPreview::Ready {
                        output: RustOutput::Generated(_),
                        ..
                    })
                ) {
                    let offset = ["\nfn main(", "\n#[test]"]
                        .iter()
                        .filter_map(|marker| preview.find(marker).map(|index| index + 1))
                        .min()
                        .unwrap_or(0);
                    state.set_selected_range(offset..offset, cx);
                }
            });
            if self.browser.rust_line_map().is_some() {
                cx.on_next_frame(window, |view, window, cx| {
                    view.link_caret(CodePane::Ruby, window, cx);
                });
            }
        }
    }

    fn clear_stale_highlights(&mut self, cx: &mut App) {
        if self.browser.rust_line_map().is_none() && self.linked_cursor.take().is_some() {
            self.ruby_highlights.clear(cx);
            self.rust_highlights.clear(cx);
        }
    }

    fn link_caret(&mut self, origin: CodePane, window: &Window, cx: &mut App) {
        let Some(line_map) = self.browser.rust_line_map() else {
            return;
        };
        let active = match origin {
            CodePane::Ruby => &self.source,
            CodePane::Rust => &self.rust,
        };
        if !active.focus_handle(cx).is_focused(window) {
            return;
        }
        let state = active.read(cx);
        let row = state.text().offset_to_point(state.cursor()).row;
        if self.linked_cursor == Some((origin, row)) {
            return;
        }
        self.linked_cursor = Some((origin, row));
        let ruby_row = match origin {
            CodePane::Ruby => Some(row),
            CodePane::Rust => line_map.ruby_line(row),
        };
        let Some(ruby_row) = ruby_row.filter(|row| !line_map.rust_ranges(*row).is_empty()) else {
            self.ruby_highlights.clear(cx);
            self.rust_highlights.clear(cx);
            return;
        };
        let rust_ranges = line_map.rust_ranges(ruby_row);
        let color = cx.theme().primary.opacity(0.22);
        self.ruby_highlights.set(
            line_decorations(self.source.read(cx), &[(ruby_row, ruby_row)], color),
            cx,
        );
        self.rust_highlights
            .set(line_decorations(self.rust.read(cx), rust_ranges, color), cx);
        match origin {
            CodePane::Ruby => reveal_lines(&self.rust, rust_ranges[0], cx),
            CodePane::Rust => reveal_lines(&self.source, (ruby_row, ruby_row), cx),
        }
    }

    fn refresh(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        if self.editor_epoch != self.browser.document_epoch {
            self.hint_revealed = false;
        }
        self.update_controls(window, cx);
        self.show_prompt(window, cx);
        self.watch(window, cx);
        if self.browser.ready_to_quit() {
            cx.quit();
        }
        cx.notify();
        window.refresh();
        window.on_next_frame(|window, _| window.refresh());
    }

    fn show_prompt(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        let Some(intent) = &self.browser.prompt else {
            return;
        };
        if self.prompt_task.is_some() {
            return;
        }
        let reset = *intent == Intent::Reset;
        let buttons = if reset {
            vec![
                PromptButton::new("Reset to original"),
                PromptButton::cancel("Cancel"),
            ]
        } else {
            vec![
                PromptButton::ok("Save"),
                PromptButton::new("Discard"),
                PromptButton::cancel("Cancel"),
            ]
        };
        let (title, message) = match intent {
            Intent::Reset => (
                "Reset this working copy?",
                "This replaces your working copy with the original example.",
            ),
            Intent::Reload => (
                "Save changes before reloading?",
                "Discard reloads the latest saved working copy.",
            ),
            Intent::Select(_) => (
                "Save changes before switching examples?",
                "Discard leaves the last saved working copy.",
            ),
            Intent::Quit => (
                "Save changes before quitting?",
                "Discard leaves the last saved working copy.",
            ),
        };
        let answer = window.prompt(PromptLevel::Warning, title, Some(message), &buttons, cx);
        self.prompt_task = Some(cx.spawn_in(window, async move |view, cx| {
            let answer = match (reset, answer.await) {
                (true, Ok(0)) => Choice::Discard,
                (false, Ok(0)) => Choice::Save,
                (false, Ok(1)) => Choice::Discard,
                _ => Choice::Cancel,
            };
            let _ = view.update_in(cx, |view, window, cx| {
                if let Some(task) = view.prompt_task.take() {
                    task.detach();
                }
                view.browser.answer(answer);
                view.refresh(window, cx);
            });
        }));
    }

    fn watch(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        if !self.browser.busy() || self.poller.is_some() {
            return;
        }
        let executor = cx.background_executor().clone();
        self.poller = Some(cx.spawn_in(window, async move |view, cx| loop {
            executor.timer(POLL_INTERVAL).await;
            let busy = view
                .update_in(cx, |view, window, cx| {
                    if view.browser.poll() {
                        view.refresh(window, cx);
                    }
                    if !view.browser.busy() {
                        if let Some(task) = view.poller.take() {
                            task.detach();
                        }
                    }
                    view.browser.busy()
                })
                .unwrap_or(false);
            if !busy {
                break;
            }
        }));
    }

    fn status(&self) -> Option<String> {
        if self.browser.finishing() {
            return Some(
                if self.browser.action().is_some() {
                    "Finishing current example..."
                } else {
                    "Finishing Rust preview..."
                }
                .into(),
            );
        }
        if self.browser.stopping() {
            return Some("Stopping example...".into());
        }
        if let Some(action) = self.browser.action() {
            return Some(
                match action {
                    Action::Catalog if self.browser.university => "Loading course...",
                    Action::Catalog => "Loading examples...",
                    Action::Select | Action::Open => "Opening working copy...",
                    Action::Save => "Saving working copy...",
                    Action::Reset => "Resetting working copy...",
                    Action::Run => "Running example...",
                    Action::RunSpecs => "Running specs...",
                    Action::Verify => "Verifying exercise...",
                    Action::Rust => unreachable!("Rust status is shown in its own pane"),
                }
                .into(),
            );
        }
        self.browser.result.as_ref().map(|result| {
            let label = match result.status.as_str() {
                "passed" => "Passed",
                "failed" => "Failed",
                "spawn_error" => "Compiler could not start",
                "signal" => "Example terminated by signal",
                "cancelled" => "Stopped",
                "timed_out" => "Timed out",
                _ => "Could not read example output",
            };
            if result.exit_code >= 0 {
                format!("{label} (exit {})", result.exit_code)
            } else {
                label.into()
            }
        })
    }

    fn catalog(&self, cx: &mut Context<Self>) -> impl IntoElement {
        let can_select = self.browser.can_act();
        let selected = self.browser.document.as_ref().map(|doc| &doc.id);
        let mut rows: Vec<AnyElement> = Vec::new();
        let mut previous_category = "";
        for (index, item) in self.browser.items.iter().enumerate() {
            if self.browser.university {
                let id = item.id.clone();
                let done = self
                    .browser
                    .progress
                    .as_ref()
                    .is_some_and(|progress| progress.completed.contains(&id));
                rows.push(
                    Button::new(("example", index))
                        .label(format!(
                            "{}  {}",
                            if done { "\u{2713}" } else { "\u{25cb}" },
                            item.title
                        ))
                        .ghost()
                        .w_full()
                        .selected(selected == Some(&item.id))
                        .disabled(!can_select)
                        .on_click(cx.listener(move |view, _, window, cx| {
                            view.request(Intent::Select(id.clone()), window, cx)
                        }))
                        .into_any_element(),
                );
                continue;
            }
            let category = item.category.as_deref().unwrap_or("Examples");
            if category != previous_category {
                rows.push(
                    div()
                        .pt_3()
                        .text_xs()
                        .child(
                            Label::new(category.to_owned()).text_color(cx.theme().muted_foreground),
                        )
                        .into_any_element(),
                );
                previous_category = category;
            }
            let id = item.id.clone();
            rows.push(
                Button::new(("example", index))
                    .label(item.title.clone())
                    .tooltip(item.kind.clone())
                    .ghost()
                    .w_full()
                    .selected(selected == Some(&item.id))
                    .disabled(!can_select)
                    .on_click(cx.listener(move |view, _, window, cx| {
                        view.request(Intent::Select(id.clone()), window, cx)
                    }))
                    .into_any_element(),
            );
        }
        div()
            .w(px(252.))
            .flex_shrink_0()
            .flex()
            .flex_col()
            .min_h_0()
            .gap_4()
            .p_5()
            .border_r_1()
            .border_color(cx.theme().border)
            .child(
                div()
                    .text_lg()
                    .child(Label::new(if self.browser.university {
                        "RustyRuby University"
                    } else {
                        APP_TITLE
                    })),
            )
            .children(self.browser.university.then(|| {
                let completed = self
                    .browser
                    .progress
                    .as_ref()
                    .map_or(0, |progress| progress.completed.len());
                div()
                    .text_sm()
                    .text_color(cx.theme().muted_foreground)
                    .child(Label::new(format!(
                        "{completed} of {} steps complete",
                        self.browser.items.len()
                    )))
            }))
            .child(
                div()
                    .text_xs()
                    .text_color(cx.theme().muted_foreground)
                    .child(
                        Label::new(self.browser.workspace().display().to_string())
                            .text_color(cx.theme().muted_foreground),
                    ),
            )
            .child(
                div()
                    .id("examples")
                    .overflow_y_scroll()
                    .flex_1()
                    .flex()
                    .flex_col()
                    .min_h_0()
                    .gap_1()
                    .children(rows),
            )
    }

    fn controls(&self, cx: &mut Context<Self>) -> impl IntoElement {
        let editable = self.browser.can_edit();
        let dirty = self
            .browser
            .document
            .as_ref()
            .is_some_and(|doc| doc.dirty());
        let mut controls = div()
            .flex()
            .flex_wrap()
            .items_center()
            .gap_2()
            .child(
                Button::new("save-draft")
                    .label("Save  \u{2318}S")
                    .disabled(!editable || !dirty)
                    .on_click(cx.listener(|view, _, window, cx| view.save(window, cx))),
            )
            .child(
                Button::new("reload-draft")
                    .label("Reload")
                    .disabled(!editable)
                    .on_click(
                        cx.listener(|view, _, window, cx| view.request(Intent::Reload, window, cx)),
                    ),
            )
            .child(
                Button::new("reset-draft")
                    .label("Reset")
                    .disabled(!editable)
                    .on_click(
                        cx.listener(|view, _, window, cx| view.request(Intent::Reset, window, cx)),
                    ),
            );
        if let Some(job) = self.browser.job() {
            controls = controls.child(
                Button::new("run-example")
                    .label(if self.browser.university {
                        "Verify  \u{2318}R".into()
                    } else {
                        format!("{}  \u{2318}R", job.label)
                    })
                    .primary()
                    .disabled(!editable)
                    .on_click(cx.listener(|view, _, window, cx| view.run(window, cx))),
            );
        }
        if self.browser.university
            && self
                .browser
                .result
                .as_ref()
                .is_some_and(|result| result.status == "passed")
        {
            if let Some(next) = self
                .browser
                .progress
                .as_ref()
                .and_then(|progress| progress.next.clone())
            {
                if self
                    .browser
                    .document
                    .as_ref()
                    .is_some_and(|doc| doc.id != next)
                {
                    controls = controls.child(
                        Button::new("continue-step")
                            .label("Continue \u{2192}")
                            .disabled(!self.browser.can_act())
                            .on_click(cx.listener(move |view, _, window, cx| {
                                view.request(Intent::Select(next.clone()), window, cx)
                            })),
                    );
                }
            }
        }
        if self.browser.action().is_some_and(Action::is_job) {
            controls = controls.child(
                Button::new("stop-example")
                    .label("Stop")
                    .disabled(!self.browser.can_stop())
                    .on_click(cx.listener(|view, _, window, cx| {
                        view.browser.stop();
                        cx.notify();
                        window.refresh();
                        window.on_next_frame(|window, _| window.refresh());
                    })),
            );
        }
        controls
    }

    fn source_pane(&self, dirty: bool, cx: &mut Context<Self>) -> impl IntoElement {
        div()
            .flex_1()
            .min_w_0()
            .min_h_0()
            .flex()
            .flex_col()
            .gap_2()
            .child(
                div()
                    .h(px(28.))
                    .flex()
                    .items_center()
                    .justify_between()
                    .gap_2()
                    .child("Ruby source")
                    .child(
                        div()
                            .flex()
                            .items_center()
                            .gap_2()
                            .children(dirty.then(|| Label::new("Unsaved changes")))
                            .children(
                                (self.browser.document.is_some()
                                    && self.browser.rust_preview.is_none())
                                .then(|| {
                                    Button::new("show-rust")
                                        .label("Show Rust")
                                        .small()
                                        .disabled(!self.browser.can_preview_rust())
                                        .on_click(cx.listener(|view, _, window, cx| {
                                            view.preview_rust(window, cx)
                                        }))
                                }),
                            ),
                    ),
            )
            .child(
                div().flex_1().min_h_0().child(
                    Editor::new(&self.source)
                        .aria_label("Example source")
                        .readonly(!self.browser.can_edit())
                        .h(relative(1.)),
                ),
            )
    }

    fn rust_pane(&self, cx: &mut Context<Self>) -> Option<impl IntoElement> {
        let preview = self.browser.rust_preview.as_ref()?;
        let (title, content) = match preview {
            RustPreview::Loading => (
                "Generated Rust",
                Label::new("Generating Rust...").into_any_element(),
            ),
            RustPreview::Stale => (
                "Generated Rust",
                Label::new("Ruby source changed. Refresh to update.").into_any_element(),
            ),
            RustPreview::Ready { output, .. } => {
                let title = match output {
                    RustOutput::Generated(_) => "Generated Rust",
                    RustOutput::Diagnostic(_) => "Rust preview diagnostic",
                };
                (
                    title,
                    Editor::new(&self.rust)
                        .aria_label(title)
                        .readonly(true)
                        .h(relative(1.))
                        .into_any_element(),
                )
            }
        };
        Some(
            div()
                .flex_1()
                .min_w_0()
                .min_h_0()
                .flex()
                .flex_col()
                .gap_2()
                .child(
                    div()
                        .h(px(28.))
                        .flex()
                        .items_center()
                        .justify_between()
                        .gap_2()
                        .child(title)
                        .child(
                            div()
                                .flex()
                                .items_center()
                                .gap_2()
                                .child(
                                    Button::new("refresh-rust")
                                        .label("Refresh")
                                        .small()
                                        .disabled(!self.browser.can_preview_rust())
                                        .on_click(cx.listener(|view, _, window, cx| {
                                            view.preview_rust(window, cx)
                                        })),
                                )
                                .child(Button::new("hide-rust").label("Hide").small().on_click(
                                    cx.listener(|view, _, window, cx| {
                                        view.browser.rust_preview = None;
                                        view.source.focus_handle(cx).focus(window, cx);
                                        view.refresh(window, cx);
                                    }),
                                )),
                        ),
                )
                .child(div().flex_1().min_h_0().child(content)),
        )
    }

    fn exercise(&self, cx: &App) -> Option<AnyElement> {
        if self.browser.university {
            return None;
        }
        let doc = self.browser.document.as_ref()?;
        let instruction = doc.instruction.as_ref()?;
        let expected = self.browser.expected.as_ref().or(doc.expected.as_ref())?;
        let mut feedback = div()
            .id("exercise-details")
            .max_h(px(148.))
            .overflow_y_scroll()
            .flex()
            .flex_col()
            .gap_2()
            .p_3()
            .rounded_md()
            .bg(cx.theme().muted)
            .child(Label::new(instruction.clone()))
            .child(Label::new(format!("Expected  {}", exact_text(expected))));
        if let Some(actual) = &self.browser.actual {
            feedback = feedback.child(Label::new(format!("Actual  {}", exact_text(actual))));
        }
        Some(feedback.into_any_element())
    }

    fn university_details(&self, cx: &mut Context<Self>) -> Option<AnyElement> {
        let doc = self.browser.document.as_ref()?;
        let item = self.browser.items.iter().find(|item| item.id == doc.id)?;
        let expected = self.browser.expected.as_ref().or(doc.expected.as_ref());
        let mut panel = div()
            .id("university-details")
            .max_h(px(170.))
            .overflow_y_scroll()
            .flex()
            .flex_col()
            .gap_2()
            .p_3()
            .rounded_md()
            .bg(cx.theme().muted);
        if let Some(why) = &item.why {
            panel = panel.child(div().text_sm().child(Label::new(format!("Why  {why}"))));
        }
        if let Some(instruction) = &doc.instruction {
            panel = panel.child(Label::new(instruction.clone()));
        }
        if let Some(expected) = expected {
            panel = panel.child(
                div()
                    .text_sm()
                    .child(format!("Expected  {}", exact_text(expected))),
            );
        }
        if let Some(hint) = &item.hint {
            panel = panel.child(
                Button::new("toggle-hint")
                    .label(if self.hint_revealed {
                        "Hide hint"
                    } else {
                        "Reveal hint"
                    })
                    .ghost()
                    .on_click(cx.listener(|view, _, window, cx| {
                        view.hint_revealed = !view.hint_revealed;
                        cx.notify();
                        window.refresh();
                        window.on_next_frame(|window, _| window.refresh());
                    })),
            );
            if self.hint_revealed {
                panel = panel.child(div().text_sm().child(Label::new(hint.clone())));
            }
        }
        Some(panel.into_any_element())
    }
}

fn line_decorations(
    editor: &EditorState,
    rows: &[(usize, usize)],
    color: Hsla,
) -> Vec<RangeDecoration> {
    let text = editor.text();
    rows.iter()
        .map(|&(first, last)| {
            let start = text.line_start_offset(first);
            let mut end = text.line_end_offset(last);
            if start == end {
                end = text.line_start_offset(last + 1);
            }
            RangeDecoration::new(start..end)
                .with_style(RangeDecorationStyle::Fill)
                .with_color(color)
        })
        .collect()
}

fn reveal_lines(editor: &Entity<EditorState>, (first, last): (usize, usize), cx: &mut App) {
    editor.update(cx, |state, cx| {
        let unfolded = state.unfold_at(Position::new(first as u32, 0), cx);
        if !unfolded && state.row_bounds(first).is_some() && state.row_bounds(last).is_some() {
            return;
        }
        if let Some(line_height) = state.line_height() {
            let row = state.display_map().buffer_line_to_display_row(first);
            state.set_scroll_y_f64(
                -(row.saturating_sub(2) as f64) * f64::from(f32::from(line_height)),
                cx,
            );
        }
    });
}

fn exact_text(text: &str) -> String {
    format!("\"{}\"", text.escape_debug())
}

fn short_text(text: &str) -> String {
    let mut chars = text.chars();
    let prefix: String = chars.by_ref().take(80).collect();
    format!(
        "{}{}",
        exact_text(&prefix),
        if chars.next().is_some() {
            "\u{2026}"
        } else {
            ""
        }
    )
}

impl Render for LearnWindow {
    fn render(&mut self, window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let doc = self.browser.document.as_ref();
        let heading = doc
            .map_or(
                if self.browser.university {
                    "Loading course..."
                } else {
                    "Choose an example"
                },
                |doc| {
                    self.browser
                        .items
                        .iter()
                        .find(|item| item.id == doc.id)
                        .map_or(doc.id.as_str(), |item| item.title.as_str())
                },
            )
            .to_owned();
        let heading = if self.browser.university
            && self
                .browser
                .progress
                .as_ref()
                .is_some_and(|progress| progress.next.is_none())
            && doc.is_none()
        {
            "All steps complete".to_owned()
        } else {
            heading
        };
        let dirty = doc.is_some_and(|doc| doc.dirty());
        let controls = self.controls(cx);
        let mut details = div()
            .min_w_0()
            .min_h_0()
            .flex_1()
            .flex()
            .flex_col()
            .gap_3()
            .p_5()
            .child(
                div()
                    .flex()
                    .when(!self.browser.university, |div| {
                        div.items_center().justify_between()
                    })
                    .when(self.browser.university, |div| div.flex_col())
                    .gap_3()
                    .child(div().text_xl().min_w_0().child(heading))
                    .child(controls),
            )
            .children(self.exercise(cx));
        if self.browser.university {
            details = details.children(self.university_details(cx));
            if self
                .browser
                .progress
                .as_ref()
                .is_some_and(|progress| progress.next.is_none())
            {
                details = details.child(
                    div()
                        .text_sm()
                        .child(Label::new("Course complete: every step verified.")),
                );
            }
        }
        if let Some(error) = &self.browser.error {
            details =
                details.child(Alert::error("core-error", error.clone()).title("Learning core"));
        }
        if let Some(outcome) = self.status() {
            let message = if self.browser.university
                && self
                    .browser
                    .result
                    .as_ref()
                    .is_some_and(|result| result.status == "failed")
            {
                if self
                    .browser
                    .result
                    .as_ref()
                    .is_some_and(|result| result.exit_code != 0)
                {
                    "Compiler or run error: see output below.".to_owned()
                } else if self.browser.expected != self.browser.actual {
                    format!(
                        "Output mismatch. Got {}",
                        short_text(self.browser.actual.as_deref().unwrap_or(""))
                    )
                } else {
                    outcome
                }
            } else {
                outcome
            };
            details = details.child(div().text_sm().child(Label::new(message)));
        }
        let stacked =
            self.browser.rust_preview.is_some() && window.viewport_size().width < px(960.);
        let compact_output = self.browser.university || stacked;
        details = details
            .child(
                div()
                    .flex_1()
                    .min_h_0()
                    .flex()
                    .when(stacked, |div| div.flex_col())
                    .gap_3()
                    .child(self.source_pane(dirty, cx))
                    .children(self.rust_pane(cx)),
            )
            .child(
                div()
                    .when(!compact_output, |div| div.flex_1())
                    .when(compact_output, |div| div.h(px(112.)))
                    .min_h_0()
                    .flex()
                    .flex_col()
                    .gap_2()
                    .child("Output")
                    .child(
                        div().flex_1().min_h_0().child(
                            Textarea::new(&self.output)
                                .aria_label("Example output")
                                .readonly(true)
                                .font_family(cx.theme().mono_font_family.clone())
                                .h_full(),
                        ),
                    )
                    .children(
                        self.browser
                            .output_truncated
                            .then_some("Output display limit reached."),
                    ),
            );
        div()
            .size_full()
            .flex()
            .bg(cx.theme().background)
            .text_color(cx.theme().foreground)
            .child(self.catalog(cx))
            .child(details)
    }
}

fn bind_action<A: gpui::Action>(
    cx: &mut Context<LearnWindow>,
    window: AnyWindowHandle,
    handle: fn(&mut LearnWindow, &mut Window, &mut Context<LearnWindow>),
    _: A,
) {
    let app = cx.weak_entity();
    App::on_action(cx, move |_: &A, cx| {
        let app = app.clone();
        cx.defer(move |cx| {
            let _ = window.update(cx, |_, window, cx| {
                app.update(cx, |view, cx| handle(view, window, cx))
            });
        });
    });
}

fn configure(cx: &mut App) {
    gpui_kit::init(cx);
    let bindings = [
        ("secondary-r", Box::new(RunExample) as Box<dyn gpui::Action>),
        ("secondary-s", Box::new(SaveDraft)),
        ("secondary-q", Box::new(QuitBrowser)),
    ]
    .into_iter()
    .map(|(key, action)| {
        KeyBinding::load(key, action, None, false, None, cx).expect("valid learning shortcut")
    })
    .collect::<Vec<_>>();
    cx.bind_keys(bindings);
    cx.set_menus([
        Menu::new(APP_TITLE).items([MenuItem::action("Quit", QuitBrowser)]),
        text_keymap::edit_menu(),
        Menu::new("Example").items([
            MenuItem::action("Save", SaveDraft),
            MenuItem::action("Run selected action", RunExample),
        ]),
    ]);
}

fn default_workspace() -> Option<PathBuf> {
    let base = std::env::var_os("XDG_DATA_HOME")
        .map(PathBuf::from)
        .filter(|path| path.is_absolute())
        .or_else(|| {
            std::env::var_os("HOME")
                .map(PathBuf::from)
                .filter(|path| path.is_absolute())
                .map(|path| path.join(".local/share"))
        })?;
    Some(base.join("rustyruby/examples"))
}

fn launch_options(args: impl IntoIterator<Item = std::ffi::OsString>) -> Option<(Launch, bool)> {
    let mut args = args.into_iter();
    let mut options = [None, None, None, None];
    let mut university = false;
    while let Some(flag) = args.next() {
        if flag == "--university" {
            if university {
                return None;
            }
            university = true;
            continue;
        }
        let slot = match flag.to_str()? {
            "--core" => 0,
            "--root" => 1,
            "--rustyrb" => 2,
            "--workspace" => 3,
            _ => return None,
        };
        if options[slot].is_some() {
            return None;
        }
        options[slot] = Some(PathBuf::from(args.next()?));
    }
    let [core, root, rustyrb, workspace] = options;
    let workspace = workspace.or_else(default_workspace)?;
    if !workspace.is_absolute() {
        return None;
    }
    Some((
        Launch {
            core: core?,
            root: root?,
            rustyrb: rustyrb?,
            workspace,
        },
        university,
    ))
}

fn launch_browser() {
    let Some((launch, university)) = launch_options(std::env::args_os().skip(1)) else {
        eprintln!("Usage: learn-browser --core PATH --root PACKAGE --rustyrb PATH [--workspace ABSOLUTE_PATH] [--university]");
        std::process::exit(2);
    };
    gpui_kit::application()
        .with_assets(gpui_kit::assets::Assets)
        .with_quit_mode(QuitMode::Explicit)
        .run(move |cx| {
            configure(cx);
            gpui_kit::open_window(
                WindowOptions {
                    window_min_size: Some(size(px(900.), px(650.))),
                    window_bounds: Some(WindowBounds::Windowed(Bounds::centered(
                        None,
                        size(px(1120.), px(760.)),
                        cx,
                    ))),
                    ..Default::default()
                },
                cx,
                move |window, cx| {
                    window.set_window_title(if university {
                        "RustyRuby University"
                    } else {
                        APP_TITLE
                    });
                    cx.activate(true);
                    window.activate_window();
                    cx.new(|cx| LearnWindow::with_mode(launch, university, window, cx))
                },
            )
            .detach_and_log_err(cx);
        });
}
