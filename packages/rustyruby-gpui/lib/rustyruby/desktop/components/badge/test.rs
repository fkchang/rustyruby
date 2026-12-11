use super::super::{DisplayValue, Tone};
use gpui_kit::{Background, Context, IntoElement, Render, TestAppContext, Window};
use gpui_kit::component::ActiveTheme;
use gpui_kit::base::test_support::texts;
use gpui_kit::test::TestWindowExt;

struct Preview;

impl Render for Preview {
    fn render(&mut self, window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        super::render("status-badge".into(), &DisplayValue {
            title: String::new(),
            text: "Done".into(),
            tone: Tone::Success,
        }, window, cx)
    }
}

#[gpui_kit::test]
fn status_keeps_a_visible_label_and_renders_the_tone(cx: &mut TestAppContext) {
    cx.update(gpui_kit::init);
    let (_, cx) = cx.add_window_view(|_, _| Preview);
    cx.update(|window, cx| {
        window.render_frame(cx);
        assert!(texts(window).iter().any(|item| item.text() == "Done" && item.visible()));
        let success: Background = cx.theme().success.into();
        assert!(window.painted_quads().iter().any(|quad| quad.background == success));
    });
}
