use super::super::{DisplayValue, Tone};
use gpui_kit::{Context, IntoElement, Render, TestAppContext, Window};
use gpui_kit::base::test_support::texts;
use gpui_kit::test::TestWindowExt;

struct Preview;

impl Render for Preview {
    fn render(&mut self, window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        super::render("preview".into(), &DisplayValue {
            title: "Status".into(), text: "Active".into(), tone: Tone::Info,
        }, window, cx)
    }
}

#[gpui_kit::test]
fn display_paints_the_supplied_title_and_text(cx: &mut TestAppContext) {
    cx.update(gpui_kit::init);
    let (_, cx) = cx.add_window_view(|_, _| Preview);
    cx.update(|window, cx| {
        window.render_frame(cx);
        let painted = texts(window);
        for expected in ["Status", "Active"] {
            assert!(painted.iter().any(|item| item.text() == expected && item.visible()));
        }
    });
}
