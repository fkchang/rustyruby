extern crate gpui_kit as gpui;

use browser::Browser;
use gpui_kit::component::{
    alert::Alert,
    button::{Button, ButtonVariants},
    input::{Textarea, TextareaState},
    label::Label,
    ActiveTheme, Disableable, Selectable,
};
use gpui_kit::*;
use process::Launch;
use protocol::Action;
use std::{path::PathBuf, time::Duration};

const POLL_INTERVAL: Duration = Duration::from_millis(35);

actions!(learn_gpui, [RunExample, CheckExample, QuitBrowser]);

struct LearnWindow {
    browser: Browser,
    source: Entity<TextareaState>,
    output: Entity<TextareaState>,
    poller: Option<Task<()>>,
}

impl LearnWindow {
    fn new(launch: Launch, window: &mut Window, cx: &mut Context<Self>) -> Self {
        let source = cx.new(|cx| TextareaState::new(window, cx));
        let output = cx.new(|cx| TextareaState::new(window, cx));
        let weak = cx.weak_entity();
        window.on_window_should_close(cx, move |_, cx| {
            let _ = weak.update(cx, |view, cx| view.quit(cx));
            false
        });
        let handle = window.window_handle();
        bind_action(
            cx,
            handle,
            |view, window, cx| view.run(Action::Run, window, cx),
            RunExample,
        );
        bind_action(
            cx,
            handle,
            |view, window, cx| view.run(Action::Check, window, cx),
            CheckExample,
        );
        bind_action(cx, handle, |view, _, cx| view.quit(cx), QuitBrowser);

        let mut view = Self {
            browser: Browser::new(launch),
            source,
            output,
            poller: None,
        };
        view.browser.catalog();
        view.watch(window, cx);
        view
    }

    fn select(&mut self, id: &str, window: &mut Window, cx: &mut Context<Self>) {
        self.browser.select(id);
        self.watch(window, cx);
        cx.notify();
    }

    fn run(&mut self, action: Action, window: &mut Window, cx: &mut Context<Self>) {
        if self.browser.run(action) {
            self.sync_text(window, cx);
        }
        self.watch(window, cx);
        cx.notify();
    }

    fn quit(&mut self, cx: &mut Context<Self>) {
        self.browser.request_quit();
        if self.browser.ready_to_quit() {
            cx.quit();
        }
        cx.notify();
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
                        view.sync_text(window, cx);
                        cx.notify();
                    }
                    if view.browser.ready_to_quit() {
                        cx.quit();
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

    fn sync_text(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        for (state, current) in [
            (&self.source, &self.browser.source),
            (&self.output, &self.browser.output),
        ] {
            if state.read(cx).value().as_ref() != current {
                state.update(cx, |state, cx| state.set_value(current.clone(), window, cx));
            }
        }
    }

    fn status(&self) -> Option<String> {
        if self.browser.finishing() {
            return Some("Finishing current example...".into());
        }
        if let Some(action) = self.browser.action() {
            return Some(
                match action {
                    Action::Catalog => "Loading examples...",
                    Action::Select | Action::Source => "Loading source...",
                    Action::Run => "Running example...",
                    Action::Check => "Checking example...",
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
        div()
            .w(px(270.))
            .flex_shrink_0()
            .flex()
            .flex_col()
            .min_h_0()
            .gap_4()
            .p_5()
            .border_r_1()
            .border_color(cx.theme().border)
            .child(div().text_lg().child(APP_TITLE))
            .child(
                div()
                    .id("examples")
                    .overflow_y_scroll()
                    .flex()
                    .flex_col()
                    .min_h_0()
                    .gap_1()
                    .children(self.browser.items.iter().enumerate().map(|(index, item)| {
                        let id = item.id.clone();
                        Button::new(("example", index))
                            .label(item.title.clone())
                            .tooltip(format!("Example type: {}", item.kind))
                            .ghost()
                            .w_full()
                            .selected(self.browser.selected.as_ref() == Some(&item.id))
                            .disabled(!can_select)
                            .on_click(
                                cx.listener(move |view, _, window, cx| {
                                    view.select(&id, window, cx)
                                }),
                            )
                    })),
            )
    }
}

impl Render for LearnWindow {
    fn render(&mut self, _: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let can_run = self.browser.can_run();
        let heading = self
            .browser
            .selected
            .as_deref()
            .map_or("Choose an example", |id| {
                self.browser
                    .items
                    .iter()
                    .find(|item| item.id == id)
                    .map_or(id, |item| item.title.as_str())
            });
        let outcome = self.status();
        let error = self.browser.error.as_ref();
        let controls = div()
            .flex()
            .gap_2()
            .child(
                Button::new("run-example")
                    .label("Run")
                    .primary()
                    .disabled(!can_run)
                    .on_click(cx.listener(|view, _, window, cx| view.run(Action::Run, window, cx))),
            )
            .child(
                Button::new("check-example")
                    .label("Check")
                    .disabled(!can_run)
                    .on_click(
                        cx.listener(|view, _, window, cx| view.run(Action::Check, window, cx)),
                    ),
            );
        let font = cx.theme().mono_font_family.clone();
        let mut details = div()
            .min_w_0()
            .min_h_0()
            .flex_1()
            .flex()
            .flex_col()
            .gap_4()
            .p_5()
            .child(
                div()
                    .flex()
                    .items_center()
                    .justify_between()
                    .gap_3()
                    .child(div().text_xl().min_w_0().child(heading.to_owned()))
                    .child(controls),
            );
        if let Some(error) = error {
            details =
                details.child(Alert::error("core-error", error.clone()).title("Learning core"));
        }
        if let Some(outcome) = outcome {
            details = details.child(div().text_sm().child(Label::new(outcome)));
        }
        details = details
            .child(
                div()
                    .flex_1()
                    .min_h_0()
                    .flex()
                    .flex_col()
                    .gap_2()
                    .child("Source")
                    .child(
                        Textarea::new(&self.source)
                            .accessibility_id("source-text")
                            .aria_label("Example source")
                            .readonly(true)
                            .font_family(font.clone())
                            .h_full(),
                    )
                    .children(
                        self.browser
                            .source_truncated
                            .then_some("Source display limit reached."),
                    ),
            )
            .child(
                div()
                    .flex_1()
                    .min_h_0()
                    .flex()
                    .flex_col()
                    .gap_2()
                    .child("Output")
                    .child(
                        Textarea::new(&self.output)
                            .accessibility_id("output-text")
                            .aria_label("Example output")
                            .readonly(true)
                            .font_family(font)
                            .h_full(),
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
        ("secondary-shift-r", Box::new(CheckExample)),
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
        Menu::new("Example").items([
            MenuItem::action("Run", RunExample),
            MenuItem::action("Check", CheckExample),
        ]),
    ]);
}

fn launch_options(args: impl IntoIterator<Item = std::ffi::OsString>) -> Option<Launch> {
    let mut args = args.into_iter();
    let mut options = [None, None, None];
    while let Some(flag) = args.next() {
        let slot = match flag.to_str()? {
            "--core" => 0,
            "--root" => 1,
            "--rustyrb" => 2,
            _ => return None,
        };
        if options[slot].is_some() {
            return None;
        }
        options[slot] = Some(PathBuf::from(args.next()?));
    }
    let [core, root, rustyrb] = options;
    Some(Launch {
        core: core?,
        root: root?,
        rustyrb: rustyrb?,
    })
}

fn launch_browser() {
    let Some(launch) = launch_options(std::env::args_os().skip(1)) else {
        eprintln!("Usage: learn-browser --core PATH --root PACKAGE --rustyrb PATH");
        std::process::exit(2);
    };
    gpui_kit::application()
        .with_assets(gpui_kit::assets::Assets)
        .with_quit_mode(QuitMode::Explicit)
        .run(move |cx| {
            configure(cx);
            gpui_kit::open_window(
                WindowOptions {
                    window_min_size: Some(size(px(780.), px(540.))),
                    window_bounds: Some(WindowBounds::Windowed(Bounds::centered(
                        None,
                        size(px(1020.), px(720.)),
                        cx,
                    ))),
                    ..Default::default()
                },
                cx,
                move |window, cx| {
                    window.set_window_title(APP_TITLE);
                    cx.new(|cx| LearnWindow::new(launch, window, cx))
                },
            )
            .detach_and_log_err(cx);
            cx.activate(true);
        });
}
