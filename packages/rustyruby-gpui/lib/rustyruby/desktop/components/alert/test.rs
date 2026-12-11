use super::super::{DisplayValue, Tone};
use gpui_kit::{transparent_white,Background, Context, IntoElement, Render, TestAppContext, Window};
use gpui_kit::component::{ActiveTheme, Colorize};
use gpui_kit::test::TestWindowExt;

struct Preview;

impl Render for Preview {
    fn render(&mut self, window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        super::render("save-error".into(), &DisplayValue {
            title: "Could not save".into(),
            text: "That record already exists.".into(),
            tone: Tone::Danger,
        }, window, cx)
    }
}

#[gpui_kit::test]
fn alert_exposes_the_specific_error_and_paints_its_tone(cx: &mut TestAppContext) {
    cx.update(gpui_kit::init);
    let (_, cx) = cx.add_window_view(|_, _| Preview);
    cx.update(|window, cx| {
        window.render_frame(cx);
        assert_eq!(window.find("save-error").label(), Some("Could not save. That record already exists."));
        let error: Background = cx.theme().danger.mix_oklab(transparent_white(), 0.04).into();
        assert!(window.painted_quads().iter().any(|quad| quad.background == error));
    });
}
