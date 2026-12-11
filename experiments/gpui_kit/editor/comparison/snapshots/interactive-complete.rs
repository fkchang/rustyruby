#![forbid(unsafe_code)]
#![allow(
    non_snake_case,
    non_camel_case_types,
    unused_variables,
    unused_parens,
    unused_mut
)]

extern crate gpui_kit as gpui;
use gpui_kit::component::button::Button;
use gpui_kit::component::checkbox::Checkbox;
use gpui_kit::component::input::{Input, InputEvent, InputState};
use gpui_kit::component::tab::{Tab, TabBar};
use gpui_kit::component::table::{Table, TableBody, TableCell, TableRow};
use gpui_kit::component::{ActiveTheme, Disableable, Selectable};
use gpui_kit::*;

#[derive(Default)]
struct LatestRows {
    input: Option<String>,
    revision: u64,
    value: Vec<String>,
    loading: bool,
}

impl LatestRows {
    fn begin(&mut self, input: String) -> Option<u64> {
        if self.input.as_ref() == Some(&input) {
            return None;
        }
        self.input = Some(input);
        self.revision = self
            .revision
            .checked_add(1)
            .expect("resource revision exhausted");
        self.loading = true;
        Some(self.revision)
    }

    fn finish(&mut self, revision: u64, rows: Vec<String>) -> bool {
        if revision != self.revision {
            return false;
        }
        // The spike uses each unique string as both row identity and display value.
        let mut seen = std::collections::HashSet::new();
        self.value = rows
            .into_iter()
            .filter(|row| seen.insert(row.clone()))
            .collect();
        self.loading = false;
        true
    }
}
gpui_kit::actions!(desktop, [DesktopQuit]);
fn install_desktop_defaults(cx: &mut App, title: &'static str, quit: bool) {
    if !quit {
        return;
    }
    cx.on_action(|_: &DesktopQuit, cx| cx.quit());
    cx.bind_keys([KeyBinding::new(
        if cfg!(target_os = "macos") {
            "cmd-q"
        } else {
            "ctrl-q"
        },
        DesktopQuit,
        None,
    )]);
    cx.set_menus([Menu::new(title).items([MenuItem::action("Quit", DesktopQuit)])]);
}
gpui_kit::actions!(intentions, [Command_profile_save, Command_profile_reset]);

#[derive(Clone)]
struct Model_profile {
    s_name: String,
    s_saved_name: String,
    s_notifications: bool,
}
impl Model_profile {
    fn new() -> Self {
        Self {
            s_name: "Forrest".to_string(),
            s_saved_name: "Forrest".to_string(),
            s_notifications: true,
        }
    }
    fn can_save(&self) -> bool {
        (!((self.s_name.clone()).is_empty()) && (self.s_name.clone() != self.s_saved_name.clone()))
    }
    fn action_save(&mut self) -> bool {
        if !self.can_save() {
            return false;
        }
        self.s_saved_name = self.s_name.clone();
        true
    }
    fn can_reset(&self) -> bool {
        true
    }
    fn action_reset(&mut self) -> bool {
        if !self.can_reset() {
            return false;
        }
        self.s_name = self.s_saved_name.clone();
        true
    }
}
struct View_profile {
    model: Model_profile,
    _subscriptions: Vec<Subscription>,
    focus: FocusHandle,
    editing: bool,
    input_name: Entity<InputState>,
}
impl View_profile {
    fn new(window: &mut Window, cx: &mut Context<Self>) -> Self {
        let model = Model_profile::new();
        let mut subscriptions = Vec::new();
        let input_name = cx.new(|cx| {
            let mut input = InputState::new(window, cx).placeholder("Name");
            input.set_value(model.s_name.clone(), window, cx);
            input
        });
        subscriptions.push(cx.subscribe_in(
            &input_name,
            window,
            |this, input, event, window, cx| {
                if matches!(event, InputEvent::Change) {
                    if !this.editing {
                        return;
                    }
                    this.model.s_name = input.read(cx).value().to_string();
                    this.changed(window, cx);
                }
            },
        ));

        let mut this = Self {
            model,
            _subscriptions: subscriptions,
            focus: cx.focus_handle(),
            editing: true,
            input_name,
        };
        this.refresh(cx);
        this
    }
    fn changed(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        if self.input_name.read(cx).value().as_ref() != self.model.s_name.as_str() {
            let value = self.model.s_name.clone();
            self.input_name
                .update(cx, |input, cx| input.set_value(value, window, cx));
        }

        self.refresh(cx);
        cx.notify();
    }
    fn refresh(&mut self, cx: &mut Context<Self>) {}
}
impl Render for View_profile {
    fn render(&mut self, _window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        div()
            .id("component")
            .key_context("profile")
            .track_focus(&self.focus)
            .w_full()
            .flex()
            .flex_col()
            .gap_3()
            .on_action(cx.listener(|this, _: &Command_profile_save, window, cx| {
                if !this.editing {
                    return;
                }
                this.model.action_save();
                this.changed(window, cx);
            }))
            .on_action(cx.listener(|this, _: &Command_profile_reset, window, cx| {
                if !this.editing {
                    return;
                }
                this.model.action_reset();
                this.changed(window, cx);
            }))
            .children(
                (!("Your profile".to_string()).is_empty())
                    .then(|| div().child("Your profile".to_string())),
            )
            .child(
                div().flex().flex_col().gap_1().child("Name").child(
                    Input::new(&self.input_name)
                        .id("name")
                        .disabled(!self.editing),
                ),
            )
            .child(
                Checkbox::new("notifications")
                    .label("Notifications")
                    .checked(self.model.s_notifications)
                    .disabled(!self.editing)
                    .on_change(cx.listener(|this, checked, window, cx| {
                        if !this.editing {
                            return;
                        }
                        this.model.s_notifications = *checked;
                        this.changed(window, cx);
                    })),
            )
            .child(
                div()
                    .flex()
                    .flex_row()
                    .gap_3()
                    .child(
                        Button::new("save")
                            .label("Save")
                            .disabled(!self.editing || !self.model.can_save())
                            .on_click(cx.listener(|this, _, window, cx| {
                                if !this.editing {
                                    return;
                                }
                                this.model.action_save();
                                this.changed(window, cx);
                            })),
                    )
                    .child(
                        Button::new("reset")
                            .label("Reset")
                            .disabled(!self.editing || !self.model.can_reset())
                            .on_click(cx.listener(|this, _, window, cx| {
                                if !this.editing {
                                    return;
                                }
                                this.model.action_reset();
                                this.changed(window, cx);
                            })),
                    ),
            )
            .children(
                (!(vec![
                    "Saved name: ".to_string(),
                    (self.model.s_saved_name.clone()).to_string(),
                ]
                .join(""))
                .is_empty())
                .then(|| {
                    div().child(
                        vec![
                            "Saved name: ".to_string(),
                            (self.model.s_saved_name.clone()).to_string(),
                        ]
                        .join(""),
                    )
                }),
            )
    }
}

gpui_kit::actions!(intentions, [Command_directory_open]);

#[derive(Clone)]
struct Model_directory {
    s_query: String,
    s_selected: String,
    s_opened: String,
}
impl Model_directory {
    fn new() -> Self {
        Self {
            s_query: "".to_string(),
            s_selected: "".to_string(),
            s_opened: "".to_string(),
        }
    }
    fn can_open(&self) -> bool {
        !((self.s_selected.clone()).is_empty())
    }
    fn action_open(&mut self) -> bool {
        if !self.can_open() {
            return false;
        }
        self.s_opened = self.s_selected.clone();
        true
    }
}
struct View_directory {
    model: Model_directory,
    _subscriptions: Vec<Subscription>,
    focus: FocusHandle,
    editing: bool,
    input_query: Entity<InputState>,
    resource_matches: LatestRows,
    task_matches: Option<Task<()>>,
}
impl View_directory {
    fn new(window: &mut Window, cx: &mut Context<Self>) -> Self {
        let model = Model_directory::new();
        let mut subscriptions = Vec::new();
        let input_query = cx.new(|cx| {
            let mut input = InputState::new(window, cx).placeholder("Find a person");
            input.set_value(model.s_query.clone(), window, cx);
            input
        });
        subscriptions.push(cx.subscribe_in(
            &input_query,
            window,
            |this, input, event, window, cx| {
                if matches!(event, InputEvent::Change) {
                    if !this.editing {
                        return;
                    }
                    this.model.s_query = input.read(cx).value().to_string();
                    this.changed(window, cx);
                }
            },
        ));

        let mut this = Self {
            model,
            _subscriptions: subscriptions,
            focus: cx.focus_handle(),
            editing: true,
            input_query,
            resource_matches: LatestRows::default(),
            task_matches: None,
        };
        this.refresh(cx);
        this
    }
    fn changed(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        if self.input_query.read(cx).value().as_ref() != self.model.s_query.as_str() {
            let value = self.model.s_query.clone();
            self.input_query
                .update(cx, |input, cx| input.set_value(value, window, cx));
        }

        self.refresh(cx);
        cx.notify();
    }
    fn refresh(&mut self, cx: &mut Context<Self>) {
        if let Some(revision) = self.resource_matches.begin(self.model.s_query.clone()) {
            self.task_matches = None;
            let input = self.model.s_query.clone();
            self.task_matches = Some(cx.spawn(async move |this, cx| {
                cx.background_executor()
                    .timer(std::time::Duration::from_millis(150))
                    .await;
                let rows = cx
                    .background_spawn(async move {
                        (|mut v_query: String| {
                            (&(vec![
                                "Ada Lovelace".to_owned(),
                                "Grace Hopper".to_owned(),
                                "Yukihiro Matsumoto".to_owned(),
                            ]))
                                .iter()
                                .filter(|&v_name| (v_name).starts_with(&(v_query).clone()))
                                .cloned()
                                .collect::<Vec<_>>()
                        })(input)
                    })
                    .await;
                let _ = this.update(cx, |this, cx| {
                    if this.resource_matches.finish(revision, rows) {
                        if !this.resource_matches.value.contains(&this.model.s_selected) {
                            this.model.s_selected.clear();
                        }
                        cx.notify();
                    }
                });
            }));
        }
    }
}
impl Render for View_directory {
    fn render(&mut self, _window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        div()
            .id("component")
            .key_context("directory")
            .track_focus(&self.focus)
            .w_full()
            .flex()
            .flex_col()
            .gap_3()
            .on_action(cx.listener(|this, _: &Command_directory_open, window, cx| {
                if !this.editing {
                    return;
                }
                this.model.action_open();
                this.changed(window, cx);
            }))
            .children(
                (!("Directory".to_string()).is_empty())
                    .then(|| div().child("Directory".to_string())),
            )
            .child(
                div()
                    .flex()
                    .flex_col()
                    .gap_1()
                    .child("Find a person")
                    .child(
                        Input::new(&self.input_query)
                            .id("query")
                            .disabled(!self.editing),
                    ),
            )
            .child(
                div()
                    .flex()
                    .flex_col()
                    .gap_2()
                    .child(if self.resource_matches.loading {
                        "Searching…"
                    } else {
                        "Select a result"
                    })
                    .child(
                        Table::new()
                            .id("matches")
                            .accessibility_label("Matches")
                            .child(TableBody::new().children(
                                self.resource_matches.value.iter().map(|value| {
                                    let selected = self.model.s_selected == *value;
                                    let key = value.clone();
                                    TableRow::new().id(SharedString::from(value.clone())).child(
                                        TableCell::new().child(
                                            Button::new("select")
                                                .label(value.clone())
                                                .selected(selected)
                                                .on_click(cx.listener(
                                                    move |this, _, window, cx| {
                                                        this.model.s_selected = key.clone();
                                                        this.changed(window, cx);
                                                    },
                                                )),
                                        ),
                                    )
                                }),
                            )),
                    ),
            )
            .child(
                Button::new("open")
                    .label("Open")
                    .disabled(!self.editing || !self.model.can_open())
                    .on_click(cx.listener(|this, _, window, cx| {
                        if !this.editing {
                            return;
                        }
                        this.model.action_open();
                        this.changed(window, cx);
                    })),
            )
            .children(
                (!(vec![
                    "Opened: ".to_string(),
                    (self.model.s_opened.clone()).to_string(),
                ]
                .join(""))
                .is_empty())
                .then(|| {
                    div().child(
                        vec![
                            "Opened: ".to_string(),
                            (self.model.s_opened.clone()).to_string(),
                        ]
                        .join(""),
                    )
                }),
            )
    }
}
struct Workspace {
    active: usize,
    tab_0: Option<Entity<View_profile>>,
    tab_1: Option<Entity<View_profile>>,
    tab_2: Option<Entity<View_directory>>,
}
impl Workspace {
    fn new(window: &mut Window, cx: &mut Context<Self>) -> Self {
        Self {
            active: 0,
            tab_0: Some(cx.new(|cx| View_profile::new(window, cx))),
            tab_1: Some(cx.new(|cx| View_profile::new(window, cx))),
            tab_2: Some(cx.new(|cx| View_directory::new(window, cx))),
        }
    }
}
impl Render for Workspace {
    fn render(&mut self, _window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let content = match self.active {
            0 => self.tab_0.as_ref().map(|v| v.clone().into_any_element()),
            1 => self.tab_1.as_ref().map(|v| v.clone().into_any_element()),
            2 => self.tab_2.as_ref().map(|v| v.clone().into_any_element()),
            _ => None,
        };
        div()
            .size_full()
            .flex()
            .flex_col()
            .gap_4()
            .p_6()
            .bg(cx.theme().background)
            .text_color(cx.theme().foreground)
            .child(
                TabBar::new("tabs")
                    .selected_index(self.active)
                    .child(Tab::new().label("Work"))
                    .child(Tab::new().label("Personal"))
                    .child(Tab::new().label("Directory"))
                    .on_click(cx.listener(|this, index, _, cx| {
                        this.active = *index;
                        cx.notify();
                    })),
            )
            .child(content.unwrap_or_else(|| div().child("This tab is closed").into_any_element()))
    }
}
fn bind_shortcuts(cx: &mut App) {
    cx.bind_keys([KeyBinding::new(
        if cfg!(target_os = "macos") {
            "cmd-s"
        } else {
            "ctrl-s"
        },
        Command_profile_save,
        Some("profile"),
    )]);
}

fn main() {
    gpui_kit::application()
        .with_assets(gpui_kit::assets::Assets)
        .with_quit_mode(QuitMode::LastWindowClosed)
        .run(|cx| {
            gpui_kit::init(cx);
            install_desktop_defaults(cx, "Ruby intentions / GPUI Kit", true);
            bind_shortcuts(cx);
            gpui_kit::open_window(
                WindowOptions {
                    window_bounds: Some(WindowBounds::Windowed(Bounds::centered(
                        None,
                        size(px(760.), px(560.)),
                        cx,
                    ))),
                    ..Default::default()
                },
                cx,
                |window, cx| {
                    window.set_window_title("Ruby intentions / GPUI Kit");
                    cx.new(|cx| Workspace::new(window, cx))
                },
            )
            .detach_and_log_err(cx);
            cx.activate(true);
        });
}
