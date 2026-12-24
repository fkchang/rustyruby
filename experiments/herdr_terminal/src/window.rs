use gpui_kit::*;
use gpui_terminal::{GridSize, TerminalStyle, TerminalView};
use herdr_terminal::{Herdr, embed::terminal_view};
use std::{
    cell::RefCell,
    rc::Rc,
    time::{Duration, Instant},
};
#[path = "probe.rs"]
mod probe;
type Pane = TerminalView<Herdr>;
type Probe = Rc<RefCell<Stats>>;
#[derive(Default)]
struct Stats {
    line: String,
    frames: u32,
    stamp: Option<Instant>,
}
struct Host {
    views: Vec<Entity<Pane>>,
    probe: Probe,
    watch: Option<Subscription>,
    size: Size<Pixels>,
    style: TerminalStyle,
    grid: GridSize,
    session: String,
    lab: bool,
}
impl Host {
    fn mount(&mut self, id: &str, window: &mut Window, cx: &mut Context<Self>) {
        let view = terminal_view(&self.session, id, self.grid, self.style.clone(), cx)
            .expect("Herdr connection");
        view.focus_handle(cx).focus(window, cx);
        if self.lab {
            self.watch = Some(cx.observe(&view, |_, _, cx| cx.notify()));
            self.probe.borrow_mut().line.clear();
        }
        if self.views.len() == 3 {
            self.views.remove(0);
        }
        self.views.push(view);
        cx.notify();
    }
}
impl Render for Host {
    fn render(&mut self, _: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let view = self.views.last().unwrap().clone();
        let node = div().size_full().child(view.clone());
        if !self.lab {
            return node;
        }
        let marker = view
            .read(cx)
            .terminal()
            .with_grid(|g| g.row_text(0).chars().take(6).collect::<String>());
        let stats = self.probe.clone();
        let counter = canvas(
            |_, _, _| (),
            move |_, _, _, _| {
                let mut s = stats.borrow_mut();
                if marker != s.line {
                    s.frames += 1;
                    s.line = marker;
                    s.stamp = Some(Instant::now())
                }
            },
        )
        .absolute()
        .size_full();
        node.w(self.size.width)
            .h(self.size.height)
            .relative()
            .child(counter)
    }
}
fn measured(style: &TerminalStyle, g: GridSize, cx: &App) -> Size<Pixels> {
    let ts = cx.text_system();
    let id = ts.resolve_font(&font(style.font_family.clone()));
    let w = f32::from(ts.em_advance(id, style.font_size).unwrap());
    let h = (f32::from(ts.ascent(id, style.font_size))
        + f32::from(ts.descent(id, style.font_size)).abs())
    .ceil();
    size(px(w * g.columns as f32 + 1.), px(h * g.rows as f32 + 1.))
}
pub fn launch(title: &'static str, family: &'static str, points: u16, columns: usize, rows: usize) {
    let mut args = std::env::args().skip(1);
    let session = args
        .next()
        .expect("pass a Herdr session name and terminal address");
    let ids: Vec<_> = args.collect();
    let lab = std::env::var_os("LAB_DIR").is_some() && session.starts_with("rr-compare-");
    assert!(ids.len() == 1 || (lab && !ids.is_empty()));
    gpui_kit::application()
        .with_assets(gpui_kit::assets::Assets)
        .with_quit_mode(QuitMode::LastWindowClosed)
        .run(move |cx| {
            gpui_kit::init(cx);
            let grid = GridSize { columns, rows };
            let style = TerminalStyle::new(family, px(points as f32));
            let dims = measured(&style, grid, cx);
            let bounds =
                Bounds::centered(None, size(dims.width + px(4.), dims.height + px(50.)), cx);
            gpui_kit::open_window(
                WindowOptions {
                    window_bounds: Some(WindowBounds::Windowed(bounds)),
                    ..Default::default()
                },
                cx,
                move |window, cx| {
                    window.set_window_title(title);
                    cx.new(|cx| {
                        let mut host = Host {
                            views: vec![],
                            size: dims,
                            probe: Default::default(),
                            watch: None,
                            grid,
                            style,
                            session,
                            lab,
                        };
                        host.mount(&ids[0], window, cx);
                        if lab {
                            probe::run(ids, host.probe.clone(), window, cx)
                        }
                        host
                    })
                },
            )
            .detach_and_log_err(cx);
            cx.activate(true);
        });
}
