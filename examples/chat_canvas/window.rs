use gpui_kit::*;

struct Canvas;
impl Render for Canvas {
    fn render(&mut self, _: &mut Window, _: &mut Context<Self>) -> impl IntoElement {
        div()
    }
}

fn launch(title: &'static str, width: f32, height: f32, sidebars: [&'static str; 2], preview_limit: usize) {
    gpui_kit::application()
        .with_assets(gpui_kit::assets::Assets)
        .with_quit_mode(QuitMode::LastWindowClosed)
        .run(move |cx| {
            gpui_kit::init(cx);
            gpui_kit::open_window(
                WindowOptions {
                    window_bounds: Some(WindowBounds::Windowed(Bounds::centered(
                        None,
                        size(px(width), px(height)),
                        cx,
                    ))),
                    ..Default::default()
                },
                cx,
                move |window, cx| {
                    window.set_window_title(title);
                    canvas_webkit::attach(window, sidebars, preview_limit);
                    cx.new(|_| Canvas)
                },
            )
            .detach_and_log_err(cx);
            cx.activate(true);
        });
}
