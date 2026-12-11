use gpui_kit::component::{badge::Badge, label::Label};

pub fn render(id: ElementId, value: &DisplayValue, _: &mut Window, cx: &mut App) -> AnyElement {
    let color = match value.tone {
        Tone::Neutral => cx.theme().muted_foreground,
        Tone::Info => cx.theme().info,
        Tone::Success => cx.theme().success,
        Tone::Warning => cx.theme().warning,
        Tone::Danger => cx.theme().danger,
    };
    div().id(id).flex().items_center().gap_2()
        .child(Badge::new().dot().color(color).child(div().size(px(6.))))
        .child(Label::new(value.text.clone())).into_any_element()
}
