use gpui_kit::component::button::Button;
use gpui_kit::test::TestWindowExt;
use gpui_kit::{
    div, AssetSource, Context, IntoElement, ParentElement, Render, TestAppContext, Window,
};

#[test]
fn selected_catalog_icons_have_distinct_embedded_svg_assets() {
    let source = super::EditorIcons;
    let file = source
        .load(super::catalog_icon("file_code").path().as_ref())
        .unwrap()
        .unwrap();
    let folder = source
        .load(super::catalog_icon("folder_open").path().as_ref())
        .unwrap()
        .unwrap();
    assert_ne!(file, folder);
    for svg in [file, folder] {
        assert!(std::str::from_utf8(&svg).unwrap().contains("<svg"));
    }
}

struct Preview;
impl Render for Preview {
    fn render(&mut self, _: &mut Window, _: &mut Context<Self>) -> impl IntoElement {
        div().child(
            Button::new("with-icon")
                .label("Ruby snippet")
                .icon(super::build("file_code")),
        )
    }
}

#[gpui_kit::test]
fn decorative_icon_keeps_the_button_accessible_name(cx: &mut TestAppContext) {
    cx.update(gpui_kit::init);
    let (_, cx) = cx.add_window_view(|_, _| Preview);
    cx.update(|window, cx| {
        window.render_frame(cx);
        assert_eq!(window.find("with-icon").label(), Some("Ruby snippet"));
    });
}
