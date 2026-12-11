use gpui_kit::component::{IconName, Sizable, popover::Popover, label::Label};

pub fn decorate(id: ElementId, content: AnyElement, text: &str, _: &mut Window, _: &mut App) -> AnyElement {
    let text = SharedString::from(text.to_owned());
    let help = Button::new("help").icon(IconName::Info).ghost().small()
        .accessibility_label("Field help").tooltip(text.clone());
    div().id(id).test_support().flex().items_start().gap_1()
        .child(div().flex_1().min_w_0().child(content))
        .child(Popover::new("field-help-popover").trigger(help)
            .child(div().max_w(px(300.)).child(Label::new(text))))
        .into_any_element()
}
