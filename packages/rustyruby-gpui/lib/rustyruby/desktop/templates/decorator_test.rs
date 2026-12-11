use gpui_kit::{AppContext, Background, Context, IntoElement, Modifiers, Render, TestAppContext, Window, point, px};
use gpui_kit::component::{ActiveTheme, button::Button};
use gpui_kit::base::test_support::texts;
use gpui_kit::test::{TestQueryExt, TestWindowExt};
use std::time::Duration;

const HELP: &str = "Choose a due date or leave it blank.";

struct Preview;

impl Render for Preview {
    fn render(&mut self, window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        super::decorate("preview".into(), Button::new("original").label("Original").into_any_element(), HELP, window, cx)
    }
}

#[gpui_kit::test]
fn decorator_preserves_its_child_and_exposes_help_to_keyboard_and_hover(cx: &mut TestAppContext) {
    cx.update(|cx| {
        gpui_kit::init(cx);
        cx.set_reduce_motion(true);
    });
    let (_, cx) = cx.add_window_view(|window, cx| {
        let view = cx.new(|_| Preview);
        gpui_kit::base::Root::new(view, window, cx)
    });
    let (center, initial_popover_quads) = cx.update(|window, cx| {
        window.render_frame(cx);
        assert_eq!(window.find("original").label(), Some("Original"));
        let help = window.within("preview").find_by_label("Field help");
        assert_eq!(help.description(), Some(HELP));
        (help.bounds().center(), popover_quads(window, cx))
    });

    cx.simulate_mouse_move(center, None, Modifiers::default());
    cx.run_until_parked();
    cx.executor().advance_clock(Duration::from_secs(2));
    cx.run_until_parked();
    cx.update(|window, cx| {
        window.refresh();
        window.render_frame(cx);
        assert!(popover_quads(window, cx) > initial_popover_quads);
    });

    cx.simulate_mouse_move(point(px(400.), px(400.)), None, Modifiers::default());
    cx.run_until_parked();
    cx.update(|window, cx| {
        for _ in 0..3 {
            window.render_frame(cx);
            if window.within("preview").find_by_label("Field help").focused() == Some(true) { break; }
            window.press("tab", cx);
        }
        window.render_frame(cx);
        assert_eq!(window.within("preview").find_by_label("Field help").focused(), Some(true));
        window.press("enter", cx);
    });
    cx.run_until_parked();
    cx.update(|window, cx| {
        window.render_frame(cx);
        assert!(texts(window).iter().any(|item| item.text() == HELP && item.visible()));
    });
}

fn popover_quads(window: &Window, cx: &gpui_kit::App) -> usize {
    let background: Background = cx.theme().tokens.popover.into();
    window.painted_quads().iter().filter(|quad| quad.background == background).count()
}
